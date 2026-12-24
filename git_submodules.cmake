# ==============================================================================
# ErimCompany CMake Helper: Git Submodules (shallow --depth 1 + sibling auto-detect)
# ==============================================================================

function(_erim_sync_submodule_gitlink PARENT_DIR SUBMODULE_PATH SIBLING_DIR)
    find_package(Git QUIET)
    if(NOT GIT_FOUND
       OR NOT EXISTS "${PARENT_DIR}/.git"
       OR NOT EXISTS "${SIBLING_DIR}/.git"
       OR EXISTS "${PARENT_DIR}/${SUBMODULE_PATH}/.git")
        return()
    endif()

    execute_process(
        COMMAND "${GIT_EXECUTABLE}" ls-files --stage -- "${SUBMODULE_PATH}"
        WORKING_DIRECTORY "${PARENT_DIR}"
        OUTPUT_VARIABLE _stage_out
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _stage_rc
        ERROR_QUIET
    )
    if(NOT _stage_rc EQUAL "0" OR NOT _stage_out MATCHES "^160000 ([0-9a-fA-F]{40})[ \t]")
        return()
    endif()
    set(_current_sha "${CMAKE_MATCH_1}")

    execute_process(
        COMMAND "${GIT_EXECUTABLE}" rev-parse HEAD
        WORKING_DIRECTORY "${SIBLING_DIR}"
        OUTPUT_VARIABLE _sibling_sha
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _head_rc
        ERROR_QUIET
    )
    if(NOT _head_rc EQUAL "0" OR "${_sibling_sha}" STREQUAL "${_current_sha}")
        return()
    endif()

    # Nao faz downgrade se o repo irmao estiver atras do commit ja pinado no submodulo
    execute_process(
        COMMAND "${GIT_EXECUTABLE}" merge-base --is-ancestor "${_sibling_sha}" "${_current_sha}"
        WORKING_DIRECTORY "${SIBLING_DIR}"
        RESULT_VARIABLE _behind_rc
        ERROR_QUIET
    )
    if(_behind_rc EQUAL "0")
        return()
    endif()

    # So atualiza o gitlink se o HEAD do repo irmao ja existir no remoto
    set(_is_pushed FALSE)
    foreach(_ref "@{u}" "origin/main" "origin/master")
        execute_process(
            COMMAND "${GIT_EXECUTABLE}" merge-base --is-ancestor "${_sibling_sha}" "${_ref}"
            WORKING_DIRECTORY "${SIBLING_DIR}"
            RESULT_VARIABLE _anc_rc
            ERROR_QUIET
        )
        if(_anc_rc EQUAL "0")
            set(_is_pushed TRUE)
            break()
        endif()
    endforeach()

    string(SUBSTRING "${_current_sha}" 0 7 _old_short)
    string(SUBSTRING "${_sibling_sha}" 0 7 _new_short)

    if(NOT _is_pushed)
        message(STATUS
            "[${PROJECT_NAME}] Submodulo '${SUBMODULE_PATH}' mantido em ${_old_short} "
            "(HEAD local ${_new_short} de '${SIBLING_DIR}' ainda nao esta no remoto)."
        )
        return()
    endif()

    execute_process(
        COMMAND "${GIT_EXECUTABLE}" update-index --cacheinfo "160000,${_sibling_sha},${SUBMODULE_PATH}"
        WORKING_DIRECTORY "${PARENT_DIR}"
        RESULT_VARIABLE _upd_rc
        ERROR_QUIET
    )
    if(_upd_rc EQUAL "0")
        message(STATUS
            "[${PROJECT_NAME}] Submodulo '${SUBMODULE_PATH}' atualizado: ${_old_short} -> ${_new_short} (via repo irmao)."
        )
    endif()
endfunction()

function(erim_ensure_git_submodule)
    cmake_parse_arguments(ARG "" "URL;PATH;CHECK_FILE;OUT_DIR;SIBLING_NAME" "SPARSE_PATHS" ${ARGN})

    if(NOT ARG_URL OR NOT ARG_PATH)
        message(FATAL_ERROR "erim_ensure_git_submodule: URL e PATH sao obrigatorios.")
    endif()

    # Detecao automatica de repositorio irmao (ex.: dentro de erim_projects/)
    if(ARG_OUT_DIR)
        if(ARG_SIBLING_NAME)
            set(_sibling_candidates "${ARG_SIBLING_NAME}")
        else()
            get_filename_component(_base_name "${ARG_PATH}" NAME)
            string(REPLACE "_" "-" _hyphen_name "${_base_name}")
            if("${_hyphen_name}" STREQUAL "${_base_name}")
                set(_sibling_candidates "${_base_name}")
            else()
                set(_sibling_candidates "${_base_name}" "${_hyphen_name}")
            endif()
        endif()

        foreach(_cand IN LISTS _sibling_candidates)
            get_filename_component(_sibling_dir "${PROJECT_SOURCE_DIR}/../${_cand}" ABSOLUTE)
            if(ARG_CHECK_FILE)
                set(_sibling_sentinel "${_sibling_dir}/${ARG_CHECK_FILE}")
            else()
                set(_sibling_sentinel "${_sibling_dir}/.git")
            endif()

            if(EXISTS "${_sibling_sentinel}" AND NOT "${_sibling_dir}" STREQUAL "${PROJECT_SOURCE_DIR}")
                _erim_sync_submodule_gitlink("${PROJECT_SOURCE_DIR}" "${ARG_PATH}" "${_sibling_dir}")
                message(STATUS "[${PROJECT_NAME}] Usando dependencia local irma: ${_sibling_dir}")
                set(${ARG_OUT_DIR} "${_sibling_dir}" PARENT_SCOPE)
                return()
            endif()
        endforeach()
    endif()

    set(_full_dir "${PROJECT_SOURCE_DIR}/${ARG_PATH}")
    if(ARG_CHECK_FILE)
        set(_sentinel "${_full_dir}/${ARG_CHECK_FILE}")
    else()
        set(_sentinel "${_full_dir}/.git")
    endif()

    if(EXISTS "${_sentinel}")
        if(ARG_OUT_DIR)
            set(${ARG_OUT_DIR} "${_full_dir}" PARENT_SCOPE)
        endif()
        return()
    endif()

    find_package(Git QUIET)
    if(NOT GIT_FOUND OR NOT EXISTS "${PROJECT_SOURCE_DIR}/.git")
        message(FATAL_ERROR
            "[${PROJECT_NAME}] Dependencia ausente: ${ARG_PATH}\n"
            "Execute: git submodule update --init --recursive --depth 1 -- ${ARG_PATH}"
        )
    endif()

    set(_is_registered FALSE)
    if(EXISTS "${PROJECT_SOURCE_DIR}/.gitmodules")
        file(READ "${PROJECT_SOURCE_DIR}/.gitmodules" _gitmodules_content)
        string(FIND "${_gitmodules_content}" "path = ${ARG_PATH}" _pos)
        if(NOT _pos EQUAL -1)
            set(_is_registered TRUE)
        endif()
    endif()

    if(_is_registered)
        message(STATUS "[${PROJECT_NAME}] Inicializando submodulo ${ARG_PATH} (--depth 1)...")
        execute_process(
            COMMAND "${GIT_EXECUTABLE}" submodule update --init --recursive --depth 1 -- "${ARG_PATH}"
            WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
            RESULT_VARIABLE _git_rc
        )
    else()
        message(STATUS "[${PROJECT_NAME}] Adicionando submodulo ${ARG_PATH} (${ARG_URL}, --depth 1)...")
        execute_process(
            COMMAND "${GIT_EXECUTABLE}" submodule add --depth 1 "${ARG_URL}" "${ARG_PATH}"
            WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
            RESULT_VARIABLE _git_rc
        )
        if(_git_rc EQUAL "0")
            execute_process(
                COMMAND "${GIT_EXECUTABLE}" config -f .gitmodules "submodule.${ARG_PATH}.shallow" true
                WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
            )
        endif()
    endif()

    if(_git_rc EQUAL "0" AND ARG_SPARSE_PATHS AND EXISTS "${_full_dir}/.git")
        message(STATUS "[${PROJECT_NAME}] Aplicando sparse-checkout em ${ARG_PATH}: ${ARG_SPARSE_PATHS}")
        execute_process(
            COMMAND "${GIT_EXECUTABLE}" sparse-checkout init --cone
            WORKING_DIRECTORY "${_full_dir}"
            RESULT_VARIABLE _sp_init_rc
        )
        if(_sp_init_rc EQUAL "0")
            execute_process(
                COMMAND "${GIT_EXECUTABLE}" sparse-checkout set ${ARG_SPARSE_PATHS}
                WORKING_DIRECTORY "${_full_dir}"
                RESULT_VARIABLE _sp_set_rc
            )
        endif()
    endif()

    if(NOT _git_rc EQUAL "0" OR NOT EXISTS "${_sentinel}")
        message(FATAL_ERROR
            "[${PROJECT_NAME}] Falha ao preparar submodulo '${ARG_PATH}' (${ARG_URL}), codigo ${_git_rc}."
        )
    endif()

    if(ARG_OUT_DIR)
        set(${ARG_OUT_DIR} "${_full_dir}" PARENT_SCOPE)
    endif()
endfunction()
