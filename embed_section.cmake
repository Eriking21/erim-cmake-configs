# ==============================================================================
# ErimCompany CMake Helper: Secção Offline Não-RAM (.erim) via .incbin
# ==============================================================================
# Uso:
#   include("${CMAKE_CURRENT_LIST_DIR}/.../erim-cmake-configs/embed_section.cmake")
#
#   # Ficheiro inteiro (ex.: manifesto # ERIM::PERM ou # ERIM::PACK)
#   erim_embed_section(${erim_target_name} "${CMAKE_CURRENT_SOURCE_DIR}/driver.erim")
#
#   # Fatia exata [SKIP .. SKIP+COUNT) (ex.: art de um .musa)
#   erim_embed_section(${erim_target_name} "${MUSA_FILE}" SKIP 0 COUNT ${ART_SIZE})
#
# Gera um .S mínimo com .incbin -> compila para .obj/.o (recompila APENAS
# quando o ficheiro de entrada mudar) e linka no target:
#   - Windows PE64: .section .erim,"r" + .section .drectve "/SECTION:.erim,RD"
#                   (IMAGE_SCN_MEM_DISCARDABLE | IMAGE_SCN_MEM_READ -> 0 RAM)
#   - Linux ELF64 : .section .erim,"" (sem SHF_ALLOC -> fora de PT_LOAD -> 0 RAM)
# ==============================================================================

include_guard(GLOBAL)

function(erim_embed_section target_name input_file)
    cmake_parse_arguments(ARG "" "SECTION;SKIP;COUNT;ALIGN;ID" "" ${ARGN})

    if(NOT ARG_SECTION)
        set(ARG_SECTION ".erim")
    endif()
    if(NOT ARG_ALIGN)
        set(ARG_ALIGN "64")
    endif()
    if(NOT ARG_ID)
        string(MD5 _id_hash "${target_name}_${ARG_SECTION}_${input_file}")
        string(SUBSTRING "${_id_hash}" 0 8 ARG_ID)
    endif()

    get_filename_component(_abs_in "${input_file}" ABSOLUTE)
    string(REPLACE "\\" "/" _asm_in "${_abs_in}")

    if(DEFINED ARG_SKIP AND DEFINED ARG_COUNT)
        set(_incbin_line ".incbin \"${_asm_in}\", ${ARG_SKIP}, ${ARG_COUNT}")
    elseif(DEFINED ARG_SKIP)
        set(_incbin_line ".incbin \"${_asm_in}\", ${ARG_SKIP}")
    elseif(DEFINED ARG_COUNT)
        set(_incbin_line ".incbin \"${_asm_in}\", 0, ${ARG_COUNT}")
    else()
        set(_incbin_line ".incbin \"${_asm_in}\"")
    endif()

    set(_out_dir "${CMAKE_CURRENT_BINARY_DIR}/erim_embed")
    file(MAKE_DIRECTORY "${_out_dir}")
    set(_asm_file "${_out_dir}/embed_${target_name}_${ARG_ID}.S")

    if(WIN32)
        set(_obj_file "${_out_dir}/embed_${target_name}_${ARG_ID}.obj")
        set(_asm_content
            ".section ${ARG_SECTION},\"r\"\n"
            ".balign ${ARG_ALIGN}\n"
            "${_incbin_line}\n"
            ".section .drectve,\"yn\"\n"
            ".ascii \" /SECTION:${ARG_SECTION},RD\"\n"
        )
    else()
        set(_obj_file "${_out_dir}/embed_${target_name}_${ARG_ID}.o")
        set(_asm_content
            ".section ${ARG_SECTION},\"\"\n"
            ".balign ${ARG_ALIGN}\n"
            "${_incbin_line}\n"
        )
    endif()

    string(JOIN "" _asm_text ${_asm_content})
    file(CONFIGURE OUTPUT "${_asm_file}" CONTENT "${_asm_text}")

    set(_cc "${CMAKE_C_COMPILER}")
    if(NOT _cc)
        set(_cc "${CMAKE_CXX_COMPILER}")
    endif()

    add_custom_command(
        OUTPUT "${_obj_file}"
        COMMAND "${_cc}" -c "${_asm_file}" -o "${_obj_file}"
        DEPENDS "${_asm_file}" "${_abs_in}"
        COMMENT "[erim_embed_section] Embedding ${ARG_SECTION} <- ${input_file}"
        VERBATIM
    )

    target_sources(${target_name} PRIVATE "${_obj_file}")
endfunction()
