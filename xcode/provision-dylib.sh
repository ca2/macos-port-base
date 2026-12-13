#!/bin/bash
set -euo pipefail

workspace=$(cd "${PORT_WORKSPACE:?}" && pwd -P)
storage="$workspace/../operating_system"
mode=${1:-build-product}

# Xcode launched from Finder may omit the CMake installation from PATH.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:/Applications/CMake.app/Contents/bin"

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
    exit 0
fi

output=${SCRIPT_OUTPUT_FILE_0:?}
profile="$storage/$CONFIGURATION"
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
mv -f "$staging/$PORT_DYLIB" "$output"
