include(FetchContent)

if(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
    include("${CMAKE_CURRENT_LIST_DIR}/MacOSMachineConfig.cmake")
    external_port_load_macos_machine_config()
    if(NOT CMAKE_OSX_DEPLOYMENT_TARGET AND PORT_MACOS_DEPLOYMENT_TARGET)
        set(CMAKE_OSX_DEPLOYMENT_TARGET "${PORT_MACOS_DEPLOYMENT_TARGET}" CACHE STRING "Minimum macOS deployment version from machine.xcconfig" FORCE)
        set(ENV{MACOSX_DEPLOYMENT_TARGET} "${PORT_MACOS_DEPLOYMENT_TARGET}")
        add_compile_options("-mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
        add_link_options("-mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
    endif()
endif()

function(external_port_source package local_source url hash output)
    if(local_source)
        set(${output} "${local_source}" PARENT_SCOPE)
        return()
    endif()
    set(FETCHCONTENT_BASE_DIR "${EXTERNAL_BUILD_ROOT}/.build/${package}/fetch")
    file(MAKE_DIRECTORY "${FETCHCONTENT_BASE_DIR}")
    file(LOCK "${FETCHCONTENT_BASE_DIR}/source.lock" GUARD FUNCTION)
    FetchContent_Declare(${package}_source
        URL "${url}" URL_HASH "SHA256=${hash}" TLS_VERIFY TRUE
        SOURCE_DIR "${EXTERNAL_BUILD_ROOT}/${package}"
        DOWNLOAD_DIR "${EXTERNAL_BUILD_ROOT}/.downloads/${package}"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE SOURCE_SUBDIR external-port-source)
    FetchContent_MakeAvailable(${package}_source)
    set(${output} "${${package}_source_SOURCE_DIR}" PARENT_SCOPE)
endfunction()

function(external_port_install_macos_library target package)
    set_property(TARGET ${target} PROPERTY VERSION)
    set_property(TARGET ${target} PROPERTY SOVERSION)
    set_target_properties(${target} PROPERTIES
        OUTPUT_NAME "${package}" DEBUG_POSTFIX "" PREFIX "lib"
        INSTALL_NAME_DIR "@rpath" BUILD_WITH_INSTALL_NAME_DIR TRUE)
    # Upstream targets may be excluded from ALL to suppress their install rules.
    if(PORT_MACOS_CODE_SIGN_IDENTITY)
        add_custom_target(external_port_build ALL
            COMMAND /usr/bin/codesign --force --sign "${PORT_MACOS_CODE_SIGN_IDENTITY}" "$<TARGET_FILE:${target}>"
            DEPENDS ${target}
            VERBATIM)
    else()
        add_custom_target(external_port_build ALL DEPENDS ${target})
    endif()
    foreach(directory IN ITEMS binary library)
        install(FILES "$<TARGET_FILE:${target}>" DESTINATION "${directory}")
    endforeach()
endfunction()
