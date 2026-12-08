#!/bin/sh
# Create a self-signed code-signing certificate in its own keychain, once.
# Why: macOS ties Accessibility and Microphone grants to the code signature. A stable certificate keeps
# them across rebuilds; ad-hoc signatures change with every build. No Apple account, no trust settings changed.
set -eu
NAME="LocalFlow Dev"
KEYCHAIN="$HOME/Library/Keychains/localflow-dev.keychain-db"
SECRET_DIR="$HOME/.config/localflow"; SECRET="$SECRET_DIR/dev-keychain-password"

if [ -f "$KEYCHAIN" ] && [ -f "$SECRET" ]; then
  security unlock-keychain -p "$(cat "$SECRET")" "$KEYCHAIN"
else
  umask 077
  mkdir -p "$SECRET_DIR"
  /usr/bin/openssl rand -hex 24 > "$SECRET"
  PASS=$(cat "$SECRET")
  TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
  cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/cert.p12" -passout "pass:$PASS"
  security create-keychain -p "$PASS" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"            # no auto-lock
  security unlock-keychain -p "$PASS" "$KEYCHAIN"
  security import "$TMP/cert.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KEYCHAIN" >/dev/null
fi
# codesign only looks in keychains on the search list: add ours, keep the existing ones.
if ! security list-keychains -d user | grep -q localflow-dev; then
  security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//' | { set --; while IFS= read -r k; do set -- "$@" "$k"; done
    security list-keychains -d user -s "$@" "$KEYCHAIN"; }
fi
security find-certificate -c "$NAME" -Z "$KEYCHAIN" | awk '/SHA-1/ {print $3}'
