#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="$PWD/ScriptToys.app"
mkdir -p "$app/Contents/MacOS"
swiftc -target "$(uname -m)-apple-macosx13.0" -module-cache-path "${TMPDIR:-/tmp}/ScriptToys-$UID" \
    macOS/*.swift -o "$app/Contents/MacOS/ScriptToys"
cp macOS/Info.plist "$app/Contents/"
codesign --force --sign - "$app"
echo "已生成 $app"
