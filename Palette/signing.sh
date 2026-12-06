#!/bin/sh
# Makes "Palit Local", a code signing identity for this Mac only, once (entry 381). build.sh signs Palit.app with it, so the
# signature stays the same from build to build and the Mac keeps Palit's Screen Recording permission: the pictures of where
# each pick was made (entry 380) and the window titles need it. An ad hoc signature is new with every build, and the Mac
# drops the permission with it.
#
# It's self-signed and trusted by nothing: no trust setting, nothing added to the login keychain, the keychain search list
# left as it was. It lives in its own keychain, with a random password beside it, outside the project, so publish.sh never
# copies it:  ~/Library/Application Support/Palit Signing/
# It never replaces an identity that's already there: a new one would drop the permission again.
#
#   sh Palette/signing.sh      then: sh Palette/build.sh, and allow Screen Recording for Palit once
set -e
DIR="$HOME/Library/Application Support/Palit Signing"
KC="$DIR/palit-local.keychain-db"
NAME="Palit Local"
if [ -f "$KC" ]; then echo "Already made: $KC"; exit 0; fi

mkdir -p "$DIR"
chmod 700 "$DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PW="$(/usr/bin/openssl rand -hex 24)"
P12="$(/usr/bin/openssl rand -hex 16)"
umask 077
printf %s "$PW" > "$DIR/password"

cat > "$TMP/x.cnf" <<EOF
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
subjectKeyIdentifier = hash
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/x.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -out "$TMP/id.p12" -passout "pass:$P12"

# create-keychain may add the new keychain to the search list; it's put back after, so nothing else ever looks in it
BEFORE="$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"
security import "$TMP/id.p12" -k "$KC" -P "$P12" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" >/dev/null
OLDIFS="$IFS"; IFS='
'
security list-keychains -d user -s $BEFORE
IFS="$OLDIFS"
echo "Made \"$NAME\" in $KC"
