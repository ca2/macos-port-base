#!/bin/bash
set -euo pipefail

workspace=$(cd "${PORT_WORKSPACE:?}" && pwd -P)
storage="$workspace/../operating_system"
mode=${1:-build-product}

# Xcode launched from Finder may omit the CMake installation from PATH.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/Applications/CMake.app/Contents/bin"

write_depfile() {
    local depfile=$1
    local target=${SCRIPT_OUTPUT_FILE_0:-}
    [[ -n "$depfile" && -n "$target" ]] || return 0
    mkdir -p "$(dirname "$depfile")"
    local esc_target
    esc_target=$(printf '%s' "$target" | sed 's/ /\\ /g')
    {
        printf '%s:' "$esc_target"
        local f esc_f
        # Track the storage directory so creating the build marker invalidates the phase.
        for f in \
            "$storage" \
            "${SRCROOT:-}/CMakeLists.txt" \
            "${SRCROOT:-}/CMakePresets.json" \
            "${SRCROOT:-}/external_build.txt" \
            "${SRCROOT:-}"/*.cmake \
            "$workspace/port/base/cmake/"*.cmake \
            "$workspace/port/base/xcode/ExternalLibrary.xcconfig" \
            "$workspace/port/base/xcode/provision-dylib.sh" \
            "$storage/include/machine.xcconfig" \
            "${helper:-}" \
            "$storage/build-storage-macos.txt"; do
            if [[ -e "$f" ]]; then
                esc_f=$(printf '%s' "$f" | sed 's/ /\\ /g')
                printf ' \\\n  %s' "$esc_f"
            fi
        done
        printf '\n'
    } > "$depfile"
}

read -r -a architectures <<< "${ARCHS:?}"
case "${architectures[*]}" in
    arm64|x86_64) package_arch="${architectures[0]}" ;;
    "arm64 x86_64"|"x86_64 arm64") package_arch=arm64-x86_64 ;;
    *) printf 'error: Unsupported macOS architectures: %s\n' "$ARCHS" >&2; exit 1 ;;
esac

if [[ "$mode" != copy ]]; then
    helper=${APPLICATION_BUILD_HELPER:?}
    if [[ ! -x "$helper" ]]; then
        printf 'error: application_build_helper is not executable at %s\n' "$helper" >&2
        exit 1
    fi
    operation=--install
    if [[ -f "$storage/build-storage-macos.txt" ]]; then
        operation=--build
    fi

    cd "$workspace"
    helper_args=("$operation" "${PORT_PACKAGE:?}" "$package_arch" "${CONFIGURATION:?}"
        --operating-system=macos "--workspace=$workspace")
    if [[ "$operation" == --build ]]; then
        helper_args+=("--store-root=${PORT_STORE_ROOT:?}")
    fi
    "$helper" "${helper_args[@]}"
fi

if [[ "$mode" == provision ]]; then
    if [[ -n "${DERIVED_FILE_DIR:-}" ]]; then
        write_depfile "$DERIVED_FILE_DIR/provision_sdk.d"
    fi
    local_count=${SCRIPT_OUTPUT_FILE_COUNT:-0}
    for ((i = 0; i < local_count; i++)); do
        out_var="SCRIPT_OUTPUT_FILE_${i}"
        out_path=${!out_var:-}
        if [[ -n "$out_path" ]]; then
            mkdir -p "$(dirname "$out_path")"
            touch "$out_path"
        fi
    done
    exit 0
fi

output=${SCRIPT_OUTPUT_FILE_0:?}
profile="$storage/storage-macos/$CONFIGURATION"
library="$profile/library/$PORT_DYLIB"
if [[ ! -f "$library" ]]; then
    library="$profile/binary/$PORT_DYLIB"
fi
if [[ ! -f "$library" ]]; then
    printf 'error: Missing provisioned %s in %s/{library,binary}\n' "$PORT_DYLIB" "$profile" >&2
    exit 1
fi

mkdir -p "$(dirname "$output")"
staging=$(mktemp -d "${output}.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
cp -p "$library" "$staging/$PORT_DYLIB"
for architecture in "${architectures[@]}"; do
    lipo "$staging/$PORT_DYLIB" -verify_arch "$architecture"
done
if [[ "${CODE_SIGNING_ALLOWED:-YES}" != "NO" ]]; then
    sign_identity="${EXPANDED_CODE_SIGN_IDENTITY:-${CODE_SIGN_IDENTITY:-}}"
    if [[ -n "$sign_identity" && "$sign_identity" != "-" ]]; then
        /usr/bin/codesign --force --sign "$sign_identity" "$staging/$PORT_DYLIB"
    fi
fi
mv -f "$staging/$PORT_DYLIB" "$output"

if [[ "$mode" != copy ]]; then
    if [[ -n "${DERIVED_FILE_DIR:-}" ]]; then
        write_depfile "$DERIVED_FILE_DIR/provision_port.d"
    fi
    local_count=${SCRIPT_OUTPUT_FILE_COUNT:-0}
    for ((i = 1; i < local_count; i++)); do
        out_var="SCRIPT_OUTPUT_FILE_${i}"
        out_path=${!out_var:-}
        if [[ -n "$out_path" && -e "$out_path" ]]; then
            touch "$out_path"
        fi
    done
fi
