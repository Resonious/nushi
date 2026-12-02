#!/bin/sh
# A keychain file of its own for the release's signing certificate (ADR
# 0055's 2026-12-02 amendment), so the key never goes into a login
# keychain or the keychain list: codesign finds it through make's
# NUSHI_SIGN_KEYCHAIN. The release workflow imports the NUSHI_SIGN_P12 secret
# into one after the build and deletes it at the end of the job; CI does the
# same with a certificate made for the run (tools/make-signing-cert.sh).
#   tools/sign-keychain.sh import <keychain>
#       a new keychain at that path holding the .p12 in NUSHI_SIGN_P12
#       (base64) under the password in NUSHI_SIGN_P12_PASSWORD, its key
#       usable by codesign only and not exportable; prints NUSHI_SIGN (the
#       identity's SHA-1), NUSHI_SIGN_KEYCHAIN and NUSHI_SIGN_SHA256 (the
#       certificate's) as name=value lines, for $GITHUB_ENV. Nothing secret
#       is printed; the .p12 is written to a private temporary file only for
#       the import.
#   tools/sign-keychain.sh delete <keychain>
#       that keychain gone, if it is there.
set -eu
fail() { echo "sign-keychain: $*" >&2; exit 1; }
[ $# = 2 ] || fail "usage: tools/sign-keychain.sh import|delete <keychain>"
kc=$2

case $1 in
import)
  [ -n "${NUSHI_SIGN_P12:-}" ] || fail "no NUSHI_SIGN_P12"
  [ -n "${NUSHI_SIGN_P12_PASSWORD:-}" ] || fail "no NUSHI_SIGN_P12_PASSWORD"
  [ ! -e "$kc" ] || fail "$kc exists"
  umask 077
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' INT TERM HUP
  printf '%s' "$NUSHI_SIGN_P12" | base64 --decode >"$tmp/sign.p12" 2>/dev/null || fail "NUSHI_SIGN_P12 isn't base64"
  # The keychain's own password: made here, used for these calls, kept
  # nowhere. The keychain locks itself after 15 minutes unused.
  pw=$(openssl rand -hex 32)
  security create-keychain -p "$pw" "$kc"
  security set-keychain-settings -lut 900 "$kc"
  security unlock-keychain -p "$pw" "$kc"
  # -x: the key can't be exported again; -T and the partition list let
  # codesign use it without asking (no one is there to answer).
  security import "$tmp/sign.p12" -k "$kc" -f pkcs12 -x -T /usr/bin/codesign -P "$NUSHI_SIGN_P12_PASSWORD" >/dev/null ||
    fail "security import refused the .p12 (a wrong password?)"
  rm -f "$tmp/sign.p12"
  security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$kc" >/dev/null 2>&1 ||
    fail "couldn't let codesign use the key"
  pw=
  security find-certificate -a -p "$kc" >"$tmp/cert.pem"
  [ "$(grep -c 'BEGIN CERTIFICATE' "$tmp/cert.pem")" = 1 ] || fail "the .p12 must hold one certificate"
  hash() { openssl x509 -in "$tmp/cert.pem" -noout -fingerprint "-$1" | sed 's/.*=//' | tr -d ':' | tr 'A-F' 'a-f'; }
  sha1=$(hash sha1)
  sha256=$(hash sha256)
  # The certificate must come with its key: an identity codesign can use.
  security find-identity -p codesigning "$kc" | grep -qi "$sha1" || fail "the .p12 has no key for its certificate"
  echo "sign-keychain: signing with the certificate whose SHA-256 is $sha256" >&2
  echo "NUSHI_SIGN=$sha1"
  echo "NUSHI_SIGN_KEYCHAIN=$kc"
  echo "NUSHI_SIGN_SHA256=$sha256"
  ;;
delete)
  if [ -e "$kc" ]; then security delete-keychain "$kc"; fi
  ;;
*)
  fail "usage: tools/sign-keychain.sh import|delete <keychain>"
  ;;
esac
