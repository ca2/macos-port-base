include(FetchContent)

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
    add_custom_target(external_port_build ALL DEPENDS ${target})
    foreach(directory IN ITEMS binary library)
        install(FILES "$<TARGET_FILE:${target}>" DESTINATION "${directory}")
    endforeach()
endfunction()
