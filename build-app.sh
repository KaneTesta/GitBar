#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${GITBAR_BUILD_DIR:-$project_dir/.build}"
verification_dir=""
if [[ "${1:-}" == --verify ]]; then
    shift
    verification_dir="$(/usr/bin/mktemp -d "/private/tmp/GitBarVerify.XXXXXXXX")"
    app="$verification_dir/GitBar.app"
    cleanup_verification() {
        local pid executable
        while read -r pid executable; do
            if [[ "$executable" == "$app/Contents/MacOS/GitBar" ]]; then
                kill -TERM "$pid" 2>/dev/null || true
            fi
        done < <(/bin/ps -axo pid=,comm=)
        local registrar=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
        if [[ -d "$app" && -x "$registrar" ]]; then
            "$registrar" -u "$app" >/dev/null 2>&1 || true
        fi
        /bin/rm -rf -- "$verification_dir"
    }
    trap cleanup_verification EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
else
    app="${1:-$build_dir/GitBar.app}"
fi
signing_identity="${GITBAR_SIGN_IDENTITY:--}"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$build_dir/ClangModuleCache}"
swift_options=(--package-path "$project_dir" --scratch-path "$build_dir" --manifest-cache local --disable-sandbox -c release)
swift build "${swift_options[@]}"
binary_dir="$(swift build "${swift_options[@]}" --show-bin-path)"

mkdir -p "$app/Contents/MacOS"
/usr/bin/install -m 755 "$binary_dir/GitBar" "$app/Contents/MacOS/GitBar"
/bin/cp "$project_dir/Support/Info.plist" "$app/Contents/Info.plist"
if [[ -n "${verification_dir:-}" ]]; then
    /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.branchline.menu.verification' "$app/Contents/Info.plist"
fi
/usr/bin/codesign --force --sign "$signing_identity" "$app"
/usr/bin/codesign --verify --strict "$app"
printf 'Built %s\n' "$app"
if [[ -n "${verification_dir:-}" && "$#" -gt 0 ]]; then
    "$@" "$app"
fi
