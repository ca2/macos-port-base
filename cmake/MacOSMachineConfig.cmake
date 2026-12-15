set(_PORT_MACOS_CMAKE_DIR "${CMAKE_CURRENT_LIST_DIR}")

function(_external_port_parse_xcconfig_file xcconfig_path visited_var dep_target_var sign_macosx_var sign_generic_var team_var)
    if(NOT EXISTS "${xcconfig_path}")
        return()
    endif()
    get_filename_component(_real_path "${xcconfig_path}" REALPATH)
    list(FIND ${visited_var} "${_real_path}" _seen_idx)
    if(NOT _seen_idx EQUAL -1)
        return()
    endif()
    list(APPEND ${visited_var} "${_real_path}")
    set(${visited_var} "${${visited_var}}" PARENT_SCOPE)

    get_filename_component(_current_dir "${_real_path}" DIRECTORY)
    file(STRINGS "${_real_path}" _lines ENCODING UTF-8)

    set(_dep_target "${${dep_target_var}}")
    set(_sign_macosx "${${sign_macosx_var}}")
    set(_sign_generic "${${sign_generic_var}}")
    set(_team "${${team_var}}")
    set(_visited "${${visited_var}}")

    foreach(_raw_line IN LISTS _lines)
        string(STRIP "${_raw_line}" _line)
        if(_line STREQUAL "" OR _line MATCHES "^//")
            continue()
        endif()

        if(_line MATCHES "^#include\\??[ \t]+\"([^\"]+)\"")
            get_filename_component(_inc_path "${_current_dir}/${CMAKE_MATCH_1}" ABSOLUTE)
            _external_port_parse_xcconfig_file("${_inc_path}" _visited _dep_target _sign_macosx _sign_generic _team)
            continue()
        endif()

        if(_line MATCHES "^([A-Za-z0-9_]+(\\[[^]]*\\])?)[ \t]*=[ \t]*(.*)$")
            set(_key "${CMAKE_MATCH_1}")
            set(_val "${CMAKE_MATCH_3}")
            string(REGEX REPLACE "[ \t]+//.*$" "" _val "${_val}")
            string(STRIP "${_val}" _val)
            if(_val MATCHES "^\"(.*)\"$")
                set(_val "${CMAKE_MATCH_1}")
            endif()
            if(_key STREQUAL "MACOSX_DEPLOYMENT_TARGET")
                set(_dep_target "${_val}")
            elseif(_key STREQUAL "CODE_SIGN_IDENTITY[sdk=macosx*]")
                set(_sign_macosx "${_val}")
            elseif(_key STREQUAL "CODE_SIGN_IDENTITY")
                set(_sign_generic "${_val}")
            elseif(_key STREQUAL "DEVELOPMENT_TEAM")
                set(_team "${_val}")
            endif()
        endif()
    endforeach()

    set(${visited_var} "${_visited}" PARENT_SCOPE)
    set(${dep_target_var} "${_dep_target}" PARENT_SCOPE)
    set(${sign_macosx_var} "${_sign_macosx}" PARENT_SCOPE)
    set(${sign_generic_var} "${_sign_generic}" PARENT_SCOPE)
    set(${team_var} "${_team}" PARENT_SCOPE)
endfunction()

function(external_port_load_macos_machine_config)
    get_filename_component(_machine_xcconfig
        "${_PORT_MACOS_CMAKE_DIR}/../../../../operating_system/include/machine.xcconfig"
        ABSOLUTE)

    set(_visited "")
    set(_dep_target "")
    set(_sign_macosx "")
    set(_sign_generic "")
    set(_team "")

    _external_port_parse_xcconfig_file(
        "${_machine_xcconfig}"
        _visited
        _dep_target
        _sign_macosx
        _sign_generic
        _team)

    if(NOT "${_sign_macosx}" STREQUAL "")
        set(_sign_name "${_sign_macosx}")
    else()
        set(_sign_name "${_sign_generic}")
    endif()

    set(_resolved_identity "-")
    if(DEFINED ENV{EXPANDED_CODE_SIGN_IDENTITY} AND NOT "$ENV{EXPANDED_CODE_SIGN_IDENTITY}" STREQUAL "")
        set(_resolved_identity "$ENV{EXPANDED_CODE_SIGN_IDENTITY}")
    elseif(NOT "${_sign_name}" STREQUAL "" AND NOT "${_sign_name}" STREQUAL "-")
        execute_process(
            COMMAND /usr/bin/security find-identity -v -p codesigning
            OUTPUT_VARIABLE _identities_out
            ERROR_QUIET
            RESULT_VARIABLE _sec_res)
        if(_sec_res EQUAL 0 AND _identities_out)
            string(REPLACE "\r" "" _identities_out "${_identities_out}")
            string(REPLACE "\n" ";" _identity_lines "${_identities_out}")
            set(_matched_hash "")
            foreach(_id_line IN LISTS _identity_lines)
                if(_id_line MATCHES "^[ \t]*[0-9]+\\)[ \t]+([0-9A-Fa-f]+)[ \t]+\"([^\"]+)\"")
                    set(_cand_hash "${CMAKE_MATCH_1}")
                    set(_cand_name "${CMAKE_MATCH_2}")
                    string(FIND "${_cand_name}" "${_sign_name}" _name_pos)
                    if(NOT _name_pos EQUAL 0)
                        continue()
                    endif()
                    if("${_team}" STREQUAL "")
                        set(_matched_hash "${_cand_hash}")
                        break()
                    endif()
                    execute_process(
                        COMMAND /usr/bin/security find-certificate -a -c "${_cand_name}" -Z -p
                        OUTPUT_VARIABLE _certs_out
                        ERROR_QUIET
                        RESULT_VARIABLE _cert_res)
                    if(_cert_res EQUAL 0 AND _certs_out)
                        string(TOUPPER "${_cand_hash}" _cand_hash_upper)
                        string(REGEX MATCH "SHA-1 hash: ${_cand_hash_upper}[\r\n]+(-----BEGIN CERTIFICATE-----[^-]*-----END CERTIFICATE-----)" _pem_match "${_certs_out}")
                        if(_pem_match)
                            set(_pem_block "${CMAKE_MATCH_1}\n")
                            string(RANDOM LENGTH 8 _rand)
                            set(_tmp_pem "/tmp/port_codesign_cert_${_rand}.pem")
                            file(WRITE "${_tmp_pem}" "${_pem_block}")
                            execute_process(
                                COMMAND /usr/bin/openssl x509 -in "${_tmp_pem}" -noout -subject
                                OUTPUT_VARIABLE _subj_out
                                ERROR_QUIET
                                RESULT_VARIABLE _ossl_res)
                            file(REMOVE "${_tmp_pem}")
                            if(_ossl_res EQUAL 0 AND _subj_out MATCHES "OU[ \t]*=[ \t]*${_team}([,/\r\n]|$)")
                                set(_matched_hash "${_cand_hash}")
                                break()
                            endif()
                        endif()
                    endif()
                endif()
            endforeach()
            if(NOT "${_matched_hash}" STREQUAL "")
                set(_resolved_identity "${_matched_hash}")
            endif()
        endif()
    endif()

    set(PORT_MACOS_DEPLOYMENT_TARGET "${_dep_target}" PARENT_SCOPE)
    set(PORT_MACOS_CODE_SIGN_IDENTITY_NAME "${_sign_name}" PARENT_SCOPE)
    set(PORT_MACOS_DEVELOPMENT_TEAM "${_team}" PARENT_SCOPE)
    set(PORT_MACOS_CODE_SIGN_IDENTITY "${_resolved_identity}" PARENT_SCOPE)
endfunction()
