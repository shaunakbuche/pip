#!/bin/bash
# Builds build/Pip.app. Needs Apple's command line tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"
app=build/Pip.app/Contents
rm -rf build/Pip.app
mkdir -p "$app/MacOS" "$app/Resources" build/cache
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -module-cache-path build/cache Sources/*.swift -o "$app/MacOS/Pip"
cp Info.plist "$app/"
cp Resources/* "$app/Resources/"
codesign --force --sign - build/Pip.app
echo "Built build/Pip.app. Move it to /Applications and open it."
