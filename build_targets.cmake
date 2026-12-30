# ==============================================================================
# ErimCompany CMake Helper: Convention-Based Build Targets (erim_set_build_targets)
# ==============================================================================
# Escaneia recursivamente <root_dir> (default: "srcs") e gera automaticamente
# targets com o nome da pasta (ou `${PROJECT_NAME}` se na raiz de <root_dir>):
#   - main(.win|.unix|.rtos|.esp32)?.cpp          -> add_executable(<nome>)
#   - shared(.win|.unix|.rtos|.esp32)?.cpp        -> add_library(<nome> SHARED)
#   - static(.win|.unix|.rtos|.esp32)?.cpp / lib  -> add_library(<nome> STATIC)
#   - object(.win|.unix|.rtos|.esp32)?.cpp        -> add_library(<nome> OBJECT)
#
# Regras:
#   - Filtra automaticamente arquivos .win. / .unix. / .rtos. / .esp32. via platform.cmake.
#   - FATAL_ERROR se uma pasta tiver mais de 1 entry point (apos filtro de SO).
#   - Targets aninhados sao suportados: arquivos de um sub-target sao excluidos
#     automaticamente do target pai (pastas comuns sem entry point pertencem ao pai).
#   - 3a passagem para `<pasta>/config.cmake` (recebe `erim_target_name`),
#     permitindo linkar qualquer target irmao/filho sem depender de ordem alfabetica.
#   - Exporta lista `ERIM_BUILD_TARGETS` no escopo chamador.
# ==============================================================================

include_guard(GLOBAL)
include("${CMAKE_CURRENT_LIST_DIR}/platform.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/embed_section.cmake")

function(erim_set_build_targets)
    if(ARGC GREATER 0)
        set(_root_rel "${ARGV0}")
    else()
        set(_root_rel "srcs")
    endif()

    if(ARGC GREATER 1 AND NOT "${ARGV1}" STREQUAL "")
        set(_root_target_name "${ARGV1}")
    else()
        set(_root_target_name "${PROJECT_NAME}")
    endif()

    if(IS_ABSOLUTE "${_root_rel}")
        set(_root_abs "${_root_rel}")
    else()
        set(_root_abs "${CMAKE_CURRENT_SOURCE_DIR}/${_root_rel}")
    endif()

    if(NOT EXISTS "${_root_abs}")
        set(ERIM_BUILD_TARGETS "" PARENT_SCOPE)
        return()
    endif()

    file(GLOB_RECURSE _all_files CONFIGURE_DEPENDS
        LIST_DIRECTORIES FALSE
        RELATIVE "${_root_abs}"
        "${_root_abs}/*")

    list(FILTER _all_files INCLUDE REGEX "\\.(c|C|cpp|CPP|cc|CC|cxx|CXX|c\\+\\+)$")
    list(FILTER _all_files EXCLUDE REGEX "(^|/)\\.[^/]+/")
    erim_filter_platform_sources(_all_files)

    if(NOT _all_files)
        set(ERIM_BUILD_TARGETS "" PARENT_SCOPE)
        return()
    endif()

    # 1a passagem: descobrir recursivamente todas as pastas com entry point (incluindo raiz ".")
    set(_target_dirs "")
    foreach(_rel_file ${_all_files})
        get_filename_component(_rel_dir "${_rel_file}" DIRECTORY)
        if(_rel_dir STREQUAL "")
            set(_rel_dir ".")
        endif()

        get_filename_component(_fname "${_rel_file}" NAME)
        set(_kind "")
        if(_fname MATCHES "^main(\\.(win|unix|rtos|esp32))?\\.(c|C|cpp|CPP|cc|CC|cxx|CXX|c\\+\\+)$")
            set(_kind "EXECUTABLE")
        elseif(_fname MATCHES "^shared(\\.(win|unix|rtos|esp32))?\\.(c|C|cpp|CPP|cc|CC|cxx|CXX|c\\+\\+)$")
            set(_kind "SHARED")
        elseif(_fname MATCHES "^(static|lib)(\\.(win|unix|rtos|esp32))?\\.(c|C|cpp|CPP|cc|CC|cxx|CXX|c\\+\\+)$")
            set(_kind "STATIC")
        elseif(_fname MATCHES "^object(\\.(win|unix|rtos|esp32))?\\.(c|C|cpp|CPP|cc|CC|cxx|CXX|c\\+\\+)$")
            set(_kind "OBJECT")
        endif()

        if(NOT _kind)
            continue()
        endif()

        if(_rel_dir STREQUAL ".")
            set(_dir_id "__ERIM_ROOT__")
            set(_disp_dir "${_root_rel}")
        else()
            string(MAKE_C_IDENTIFIER "${_rel_dir}" _dir_id)
            set(_disp_dir "${_root_rel}/${_rel_dir}")
        endif()

        if(DEFINED "_erim_dir_kind_${_dir_id}")
            message(FATAL_ERROR
                "[erim_set_build_targets] Pasta '${_disp_dir}' possui multiplos entry points: "
                "'${_erim_dir_entry_${_dir_id}}' e '${_fname}'."
            )
        endif()

        set("_erim_dir_kind_${_dir_id}" "${_kind}")
        set("_erim_dir_entry_${_dir_id}" "${_fname}")
        list(APPEND _target_dirs "${_rel_dir}")
    endforeach()

    # 2a passagem: coletar srcs exclusivos de cada target (excluindo sub-targets) e criar targets
    set(_created_targets "")
    foreach(_rel_dir ${_target_dirs})
        if(_rel_dir STREQUAL ".")
            set(_dir_id "__ERIM_ROOT__")
            set(_disp_dir "${_root_rel}")
            set(_folder_name "${_root_target_name}")
            set(_cfg_path "${_root_abs}/config.cmake")
        else()
            string(MAKE_C_IDENTIFIER "${_rel_dir}" _dir_id)
            set(_disp_dir "${_root_rel}/${_rel_dir}")
            get_filename_component(_folder_name "${_rel_dir}" NAME)
            set(_cfg_path "${_root_abs}/${_rel_dir}/config.cmake")
        endif()

        set(_kind "${_erim_dir_kind_${_dir_id}}")
        if(_kind STREQUAL "SHARED" AND (ERIM_SHARED_AS_STATIC OR ESP_PLATFORM OR ERIM_RTOS))
            set(_kind "STATIC")
        endif()
        string(REPLACE " " "_" _target_name "${_folder_name}")

        if(_target_name IN_LIST _created_targets)
            message(FATAL_ERROR
                "[erim_set_build_targets] Nome de target duplicado '${_target_name}' "
                "(conflito em '${_disp_dir}')."
            )
        endif()
        if(TARGET "${_target_name}")
            continue()
        endif()

        # Sub-targets aninhados dentro desta pasta
        set(_nested_dirs "")
        foreach(_other_dir ${_target_dirs})
            if(_other_dir STREQUAL _rel_dir OR _other_dir STREQUAL ".")
                continue()
            endif()
            if(_rel_dir STREQUAL ".")
                list(APPEND _nested_dirs "${_other_dir}")
            else()
                string(FIND "${_other_dir}" "${_rel_dir}/" _pos)
                if(_pos EQUAL 0)
                    list(APPEND _nested_dirs "${_other_dir}")
                endif()
            endif()
        endforeach()

        set(_target_srcs "")
        foreach(_rel_file ${_all_files})
            if(NOT _rel_dir STREQUAL ".")
                string(FIND "${_rel_file}" "${_rel_dir}/" _pos)
                if(NOT _pos EQUAL 0)
                    continue()
                endif()
            endif()

            set(_in_nested FALSE)
            foreach(_nested ${_nested_dirs})
                string(FIND "${_rel_file}" "${_nested}/" _npos)
                if(_npos EQUAL 0)
                    set(_in_nested TRUE)
                    break()
                endif()
            endforeach()

            if(NOT _in_nested)
                list(APPEND _target_srcs "${_root_abs}/${_rel_file}")
            endif()
        endforeach()

        if(_kind STREQUAL "EXECUTABLE")
            add_executable("${_target_name}" ${_target_srcs})
            message(STATUS "[erim_set_build_targets] EXECUTABLE: ${_target_name} (${_disp_dir})")
        else()
            add_library("${_target_name}" ${_kind} ${_target_srcs})
            message(STATUS "[erim_set_build_targets] ${_kind} LIB: ${_target_name} (${_disp_dir})")
        endif()

        if(EXISTS "${_cfg_path}")
            set("_erim_target_config_${_target_name}" "${_cfg_path}")
        endif()

        # Auto-embutir ficheiro offline `.erim` ou `.erim_perm` na secção `.erim` (0 RAM)
        get_filename_component(_target_dir_abs "${_cfg_path}" DIRECTORY)
        if(EXISTS "${_target_dir_abs}/.erim")
            erim_embed_section("${_target_name}" "${_target_dir_abs}/.erim")
        elseif(EXISTS "${_target_dir_abs}/.erim_perm")
            erim_embed_section("${_target_name}" "${_target_dir_abs}/.erim_perm")
        endif()

        list(APPEND _created_targets "${_target_name}")
    endforeach()

    # 3a passagem: incluir config.cmake apos todos os targets existirem
    foreach(_target_name ${_created_targets})
        if(DEFINED "_erim_target_config_${_target_name}")
            set(erim_target_name "${_target_name}")
            include("${_erim_target_config_${_target_name}}")
        endif()
    endforeach()

    set(ERIM_BUILD_TARGETS "${_created_targets}" PARENT_SCOPE)
endfunction()

function(erim_configure_driver target_name)
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/includes")
        target_include_directories(${target_name} PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/includes")
    endif()

    if(TARGET erim::snapshots_headers)
        target_link_libraries(${target_name} PRIVATE erim::snapshots_headers)
    endif()
    if(TARGET erim::pools_headers)
        target_link_libraries(${target_name} PRIVATE erim::pools_headers)
    endif()
    if(TARGET erim::primitives)
        target_link_libraries(${target_name} PRIVATE erim::primitives)
    endif()

    target_compile_features(${target_name} PRIVATE cxx_std_23)

    if(WIN32)
        target_compile_definitions(${target_name} PRIVATE
            UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX _WIN32_WINNT=0x0A00
        )
    endif()

    if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
        target_compile_options(${target_name} PRIVATE -Wall -Wextra -Wpedantic -Werror)
    endif()

    set_target_properties(${target_name} PROPERTIES PREFIX "")

    if(DEFINED ERIM_RUNTIME_OUT_DIR AND NOT "${ERIM_RUNTIME_OUT_DIR}" STREQUAL "")
        set_target_properties(${target_name} PROPERTIES
            RUNTIME_OUTPUT_DIRECTORY                "${ERIM_RUNTIME_OUT_DIR}/drivers"
            RUNTIME_OUTPUT_DIRECTORY_DEBUG          "${ERIM_RUNTIME_OUT_DIR}/drivers"
            RUNTIME_OUTPUT_DIRECTORY_RELEASE        "${ERIM_RUNTIME_OUT_DIR}/drivers"
            RUNTIME_OUTPUT_DIRECTORY_RELWITHDEBINFO "${ERIM_RUNTIME_OUT_DIR}/drivers"
            RUNTIME_OUTPUT_DIRECTORY_MINSIZEREL     "${ERIM_RUNTIME_OUT_DIR}/drivers"
            LIBRARY_OUTPUT_DIRECTORY                "${ERIM_RUNTIME_OUT_DIR}/drivers"
            LIBRARY_OUTPUT_DIRECTORY_DEBUG          "${ERIM_RUNTIME_OUT_DIR}/drivers"
            LIBRARY_OUTPUT_DIRECTORY_RELEASE        "${ERIM_RUNTIME_OUT_DIR}/drivers"
            LIBRARY_OUTPUT_DIRECTORY_RELWITHDEBINFO "${ERIM_RUNTIME_OUT_DIR}/drivers"
            LIBRARY_OUTPUT_DIRECTORY_MINSIZEREL     "${ERIM_RUNTIME_OUT_DIR}/drivers"
        )
    endif()
endfunction()

# ==============================================================================
# Auto-descoberta de plugins de auditoria (<repo>/audits/*.cpp ou plugins/*.cpp)
# ==============================================================================
function(erim_add_audit_plugins src_dir out_dir)
    if(NOT EXISTS "${src_dir}")
        return()
    endif()
    file(GLOB _audit_srcs CONFIGURE_DEPENDS "${src_dir}/*.cpp")
    foreach(_psrc IN LISTS _audit_srcs)
        get_filename_component(_pname "${_psrc}" NAME_WE)
        string(REPLACE "-" "_" _ptarget "audit_plugin_${_pname}")
        if(TARGET "${_ptarget}")
            continue()
        endif()
        add_library(${_ptarget} MODULE "${_psrc}")
        set_target_properties(${_ptarget} PROPERTIES
            OUTPUT_NAME "${_pname}"
            PREFIX ""
            LIBRARY_OUTPUT_DIRECTORY                "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY                "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
        )
        target_compile_features(${_ptarget} PRIVATE cxx_std_23)
    endforeach()
endfunction()

# ==============================================================================
# Auto-descoberta de plugins de benchmark (<repo>/benchmarks/*.cpp ou plugins/*.cpp)
# ==============================================================================
function(erim_add_benchmark_plugins src_dir out_dir bench_inc_dir)
    if(NOT EXISTS "${src_dir}")
        return()
    endif()
    get_filename_component(_repo_dir "${src_dir}" DIRECTORY)
    file(GLOB _bench_srcs CONFIGURE_DEPENDS "${src_dir}/*.cpp")
    foreach(_psrc IN LISTS _bench_srcs)
        get_filename_component(_pname "${_psrc}" NAME_WE)
        string(REPLACE "-" "_" _ptarget "bench_plugin_${_pname}")
        if(TARGET "${_ptarget}")
            continue()
        endif()
        add_library(${_ptarget} MODULE "${_psrc}")
        target_include_directories(${_ptarget} PRIVATE "${bench_inc_dir}")
        if(EXISTS "${_repo_dir}/includes")
            target_include_directories(${_ptarget} PRIVATE "${_repo_dir}/includes")
        endif()
        target_compile_features(${_ptarget} PRIVATE cxx_std_23)
        set_target_properties(${_ptarget} PROPERTIES
            OUTPUT_NAME "${_pname}"
            PREFIX ""
            LIBRARY_OUTPUT_DIRECTORY                "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY                "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
        )
    endforeach()
endfunction()

# ==============================================================================
# Auto-descoberta de plugins de teste (<repo>/tests/plugins/*.cpp ou plugins/*.cpp)
# ==============================================================================
function(erim_add_test_plugins src_dir out_dir test_inc_dir)
    if(NOT EXISTS "${src_dir}")
        return()
    endif()
    get_filename_component(_parent_dir "${src_dir}" DIRECTORY)
    get_filename_component(_parent_name "${_parent_dir}" NAME)
    if(_parent_name STREQUAL "tests")
        get_filename_component(_repo_dir "${_parent_dir}" DIRECTORY)
    else()
        set(_repo_dir "${_parent_dir}")
    endif()
    file(GLOB _test_srcs CONFIGURE_DEPENDS "${src_dir}/*.cpp")
    foreach(_psrc IN LISTS _test_srcs)
        get_filename_component(_pname "${_psrc}" NAME_WE)
        string(REPLACE "-" "_" _ptarget "test_plugin_${_pname}")
        if(TARGET "${_ptarget}")
            continue()
        endif()
        add_library(${_ptarget} MODULE "${_psrc}")
        target_include_directories(${_ptarget} PRIVATE "${test_inc_dir}")
        if(EXISTS "${_repo_dir}/includes")
            target_include_directories(${_ptarget} PRIVATE "${_repo_dir}/includes")
        endif()
        if(EXISTS "${_repo_dir}/driver/includes")
            target_include_directories(${_ptarget} PRIVATE "${_repo_dir}/driver/includes")
        endif()
        target_compile_features(${_ptarget} PRIVATE cxx_std_23)
        if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
            target_compile_options(${_ptarget} PRIVATE -Wall -Wextra -Wpedantic -Werror)
        endif()
        set_target_properties(${_ptarget} PROPERTIES
            OUTPUT_NAME "${_pname}"
            PREFIX ""
            LIBRARY_OUTPUT_DIRECTORY                "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            LIBRARY_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY                "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_DEBUG          "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELEASE        "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_RELWITHDEBINFO "${out_dir}"
            RUNTIME_OUTPUT_DIRECTORY_MINSIZEREL     "${out_dir}"
        )
    endforeach()
endfunction()
