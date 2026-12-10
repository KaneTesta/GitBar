#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
build_dir="${GITBAR_BUILD_DIR:-$project_dir/.build}"
app="${1:-$build_dir/GitBar.app}"
signing_identity="${GITBAR_SIGN_IDENTITY:--}"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$build_dir/ClangModuleCache}"
swift_options=(--package-path "$project_dir" --scratch-path "$build_dir" --manifest-cache local --disable-sandbox -c release)
swift build "${swift_options[@]}"
binary_dir="$(swift build "${swift_options[@]}" --show-bin-path)"

mkdir -p "$app/Contents/MacOS"
/usr/bin/install -m 755 "$binary_dir/GitBar" "$app/Contents/MacOS/GitBar"
/bin/cp "$project_dir/Support/Info.plist" "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign "$signing_identity" "$app"
/usr/bin/codesign --verify --strict "$app"
printf 'Built %s\n' "$app"
