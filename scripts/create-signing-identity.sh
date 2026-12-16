#!/bin/zsh
# Creates a self-signed code-signing certificate, "GrabGist Local Signing", in your
# login keychain. scripts/build-app.sh uses it automatically when it exists.
#
# Why: macOS ties the Screen Recording permission to the app's signature. An ad-hoc
# signature is a hash of the exact build, so every rebuild looks like a new app and
# the permission is lost. A certificate keeps the identity stable across rebuilds.
#
# The certificate only signs builds on this Mac; it is not trusted by anything else.
# Remove it with:  security delete-identity -c "GrabGist Local Signing"
set -euo pipefail

NAME="GrabGist Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
    echo "\"$NAME\" already exists."
    exit 0
fi

WORK="$(mktemp -d)"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT
PASS="$(openssl rand -hex 16)"

cat > "$WORK/cert.cnf" <<CNF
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

openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null
# macOS's `security import` only reads the older PKCS#12 encryption.
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 \
    -passout "pass:$PASS" -out "$WORK/identity.p12"

# -T lets codesign use the key without a keychain prompt on every build.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\". Run scripts/build-app.sh to sign with it."
