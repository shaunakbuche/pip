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
# With a key from make-signing-key.sh, macOS sees every build as the same app and keeps its permissions.
keychain="${PIP_KEYCHAIN:-$HOME/Library/Keychains/pip-signing.keychain-db}"
secret="${PIP_SECRET:-$HOME/Library/Application Support/Pip/signing-password}"
if [ -f "$keychain" ] && [ -f "$secret" ]; then
  security unlock-keychain -p "$(cat "$secret")" "$keychain"
  id=$(security find-certificate -c "Pip Local Signing" -Z "$keychain" | awk '/SHA-1/ {print $NF}')
  # codesign only looks in listed keychains, so this one is listed for a moment.
  listed=$(security list-keychains -d user)
  relist() { eval "security list-keychains -d user -s $(echo "$listed" | tr '\n' ' ') $1"; }
  trap 'relist ""' EXIT
  relist '"$keychain"'
  codesign --force --keychain "$keychain" --sign "$id" build/Pip.app
else
  echo "No signing key, so macOS will ask for permissions again. Run ./make-signing-key.sh once to stop that."
  codesign --force --sign - build/Pip.app
fi
echo "Built build/Pip.app. Move it to /Applications and open it."
