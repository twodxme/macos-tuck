#!/usr/bin/env bash
# Make Tuck's self-signed code signing certificate, once. Signing every
# release with it keeps the designated requirement the same
# (identifier "com.twodxme.tuck" and certificate leaf = H"..."), so macOS
# keeps Tuck's Accessibility permission across updates. It is not an Apple
# Developer ID: Gatekeeper still asks for the one-time Open Anyway.
#
#   scripts/make-signing-cert.sh            -> prints the two GitHub secrets
#
# Add them to the repository (Settings -> Secrets and variables -> Actions):
#   SIGNING_CERT_P12           base64 of the .p12
#   SIGNING_CERT_PASSWORD      its password
# Keep the .p12 somewhere safe and offline: anyone holding it can sign a
# build that macOS treats as Tuck. Once releases use it, don't replace it,
# or users have to grant Accessibility one more time.
set -euo pipefail
out="${1:-$HOME/tuck-signing}"
mkdir -p "$out"
chmod 700 "$out"
cd "$out"
cat > cert.cnf <<'CNF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=Tuck Self-Signed Code Signing
O=twodxme
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
openssl req -x509 -newkey rsa:3072 -nodes -keyout key.pem -out cert.pem -days 7300 -config cert.cnf 2>/dev/null
password=$(openssl rand -base64 24)
# -legacy: macOS's security tool can't read OpenSSL 3's default p12 cipher.
openssl pkcs12 -export -legacy -inkey key.pem -in cert.pem -out tuck-signing.p12 -passout "pass:$password" 2>/dev/null \
  || openssl pkcs12 -export -inkey key.pem -in cert.pem -out tuck-signing.p12 -passout "pass:$password"
rm key.pem cert.cnf
echo "wrote $out/tuck-signing.p12"
echo
echo "SIGNING_CERT_PASSWORD:"
echo "$password"
echo
echo "SIGNING_CERT_P12:"
base64 < tuck-signing.p12
