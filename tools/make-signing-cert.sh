#!/bin/sh
# Makes the certificate the Mac app's releases are signed with (ADR 0055's
# 2026-12-02 amendment): a self-signed code-signing certificate valid for
# ten years and its RSA key, written only into a password-protected .p12
# (the NUSHI_SIGN_P12 secret, base64), and the certificate's SHA-256 into
# packaging/signing-cert.sha256, which a release compares with the
# certificate that signed it. It sets no secret and runs no gh:
# docs/development.md's Signing says what to do with the .p12.
# The .p12's password comes from stdin when that is a pipe, else from a
# prompt on the terminal; never from an argument, where ps would show it.
# The key is never written unencrypted: openssl writes it encrypted with
# that password into a private temporary folder, removed on exit.
# Prints the certificate's subject and SHA-256, and nothing secret.
# Usage: tools/make-signing-cert.sh <out.p12> [<fingerprint file>]
set -eu
fail() { echo "make-signing-cert: $*" >&2; exit 1; }
[ $# -ge 1 ] && [ $# -le 2 ] || fail "usage: tools/make-signing-cert.sh <out.p12> [<fingerprint file>]"
out=$1
fingerprint=${2:-$(dirname "$0")/../packaging/signing-cert.sha256}
name="Nushi Release Signing"
[ ! -e "$out" ] || fail "$out exists; pick another path"
command -v openssl >/dev/null || fail "no openssl"

umask 077
tmp=$(mktemp -d)
echo_off=
cleanup() {
  [ -z "$echo_off" ] || stty echo 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

if [ -t 0 ]; then
  echo_off=1
  stty -echo
  printf 'Password for the .p12: ' >&2
  IFS= read -r pw
  printf '\nThe same again: ' >&2
  IFS= read -r again
  stty echo
  echo_off=
  echo >&2
  [ "$pw" = "$again" ] || fail "the two passwords differ"
  again=
else
  IFS= read -r pw || [ -n "$pw" ] || fail "no password on stdin"
fi
[ "${#pw}" -ge 16 ] || fail "the password needs 16 characters at least (a generated one is best)"

# The certificate's own settings, so the machine's openssl.cnf adds
# nothing (its CA extensions would clash): a leaf for code signing only.
cat >"$tmp/req.cnf" <<EOF
[req]
prompt = no
distinguished_name = dn
x509_extensions = ext
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF

# printf is the shell's own, so the password is on no command line.
printf '%s\n' "$pw" | openssl req -x509 -config "$tmp/req.cnf" -newkey rsa:3072 -sha256 -days 3650 \
  -keyout "$tmp/key.pem" -passout stdin -out "$tmp/cert.pem" 2>"$tmp/err" ||
  fail "openssl req failed: $(cat "$tmp/err")"
# Both passwords from stdin: openssl reads the first line for the key and
# the next for the .p12. Its own ciphers: macOS's security import reads
# OpenSSL 3's and 4's (AES) and the system LibreSSL's (3DES) alike.
printf '%s\n%s\n' "$pw" "$pw" | openssl pkcs12 -export -name "$name" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -passin stdin -passout stdin -out "$out" 2>"$tmp/err" ||
  fail "openssl pkcs12 failed: $(cat "$tmp/err")"
pw=

sha=$(openssl x509 -in "$tmp/cert.pem" -noout -fingerprint -sha256 | sed 's/.*=//' | tr -d ':' | tr 'A-F' 'a-f')
printf '%s\n' "$sha" >"$fingerprint"
chmod 644 "$fingerprint"
openssl x509 -in "$tmp/cert.pem" -noout -subject
echo "SHA-256: $sha"
echo "Wrote $out and $fingerprint."
