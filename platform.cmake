# ==============================================================================
# ErimCompany CMake Helper: Cross-Platform Source Filtering
#   Desktop:  .win. / .unix.
#   Embedded: .rtos. (FreeRTOS / LwIP / Zephyr) + .esp32. (ESP-IDF overrides)
# ==============================================================================

include_guard(GLOBAL)

function(erim_filter_platform_sources sources_var)
    set(filtered "${${sources_var}}")
    if(ESP_PLATFORM)
        list(FILTER filtered EXCLUDE REGEX "\\.(win|unix)\\.")
        # If both <stem>.rtos.<ext> and <stem>.esp32.<ext> exist, .esp32. wins
        set(_esp32_overrides "")
        foreach(_f IN LISTS filtered)
            if(_f MATCHES "^(.+)\\.esp32\\.([^.]+)$")
                list(APPEND _esp32_overrides "${CMAKE_MATCH_1}.rtos.${CMAKE_MATCH_2}")
            endif()
        endforeach()
        if(_esp32_overrides)
            list(REMOVE_ITEM filtered ${_esp32_overrides})
        endif()
    elseif(ERIM_RTOS)
        list(FILTER filtered EXCLUDE REGEX "\\.(win|unix|esp32)\\.")
    elseif(WIN32)
        list(FILTER filtered EXCLUDE REGEX "\\.(unix|rtos|esp32)\\.")
    else()
        list(FILTER filtered EXCLUDE REGEX "\\.(win|rtos|esp32)\\.")
    endif()
    set(${sources_var} "${filtered}" PARENT_SCOPE)
endfunction()
