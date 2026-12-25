# ==============================================================================
# ErimCompany CMake Helper: POST_BUILD Static Driver Audit (erim_enable_driver_audit)
# ==============================================================================
# Uso em driver/srcs/<nome>/config.cmake:
#   include("${CMAKE_CURRENT_LIST_DIR}/.../erim-cmake-configs/driver_audit.cmake")
#   erim_enable_driver_audit(${erim_target_name} [UID_ALLOW <path>] [GLOBAL_ALLOW <path>])
#
# Se erim-driver-audit.exe estiver disponível (build irmão ou PATH), corre o
# auditor estático PE64/ELF64 automaticamente após o link da DLL/SO!
# ==============================================================================

include_guard(GLOBAL)

function(erim_enable_driver_audit target_name)
    cmake_parse_arguments(ARG "NO_ABI" "GLOBAL_ALLOW;UID_ALLOW;RULES" "" ${ARGN})

    find_program(_erim_audit_bin
        NAMES erim-driver-audit erim-driver-audit.exe
        HINTS
            "${CMAKE_CURRENT_LIST_DIR}/../erim-driver-audit/.build"
            "${CMAKE_CURRENT_LIST_DIR}/../erim-driver-audit/bin"
            "${CMAKE_BINARY_DIR}/erim_driver_audit"
    )

    if(NOT _erim_audit_bin)
        return()
    endif()

    set(_cmd "${_erim_audit_bin}" "$<TARGET_FILE:${target_name}>")
    if(ARG_GLOBAL_ALLOW)
        list(APPEND _cmd "--allow" "${ARG_GLOBAL_ALLOW}")
    endif()
    if(ARG_UID_ALLOW)
        list(APPEND _cmd "--uid-allow" "${ARG_UID_ALLOW}")
    endif()
    if(ARG_RULES)
        list(APPEND _cmd "--rules" "${ARG_RULES}")
    endif()
    if(ARG_NO_ABI)
        list(APPEND _cmd "--no-abi")
    endif()

    add_custom_command(TARGET ${target_name} POST_BUILD
        COMMAND ${_cmd}
        COMMENT "[erim-driver-audit] Auditing $<TARGET_FILE_NAME:${target_name}>"
        VERBATIM
    )
endfunction()
