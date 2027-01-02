#!/bin/bash
# Makes a certificate that only signs Pip on this Mac, so macOS keeps Pip's permissions after an update. Run it once. build.sh finds it by itself.
# The key stays in its own keychain and is never uploaded. To undo: security delete-keychain "$HOME/Library/Keychains/pip-signing.keychain-db"
set -euo pipefail
keychain="${PIP_KEYCHAIN:-$HOME/Library/Keychains/pip-signing.keychain-db}"
secret="${PIP_SECRET:-$HOME/Library/Application Support/Pip/signing-password}"
[ -e "$keychain" ] && { echo "The key is already there: $keychain"; exit 0; }
umask 077
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p "$(dirname "$secret")"
/usr/bin/openssl rand -hex 24 | tr -d '\n' > "$secret"
cat > "$work/conf" <<'CONF'
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = Pip Local Signing
[usage]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/conf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -name "Pip Local Signing" -out "$work/both.p12" -passout "file:$secret"
security create-keychain -p "$(cat "$secret")" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$(cat "$secret")" "$keychain"
security import "$work/both.p12" -k "$keychain" -P "$(cat "$secret")" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$(cat "$secret")" "$keychain" >/dev/null 2>&1
echo "Made the key. Now run ./build.sh"
