#!/bin/sh
# A keychain file of its own for the release's signing certificate (ADR
# 0055's 2026-12-02 amendment), so the key never goes into a login keychain.
# It is on the user's keychain list from import to delete: codesign's
# --keychain only narrows its search to a keychain on that list (Apple's
# DTS, forum thread 728073; GitHub's macOS 26 runner found no identity
# without it), and delete takes it off again. The release's sign job
# imports the NUSHI_SIGN_P12 secret into one on a runner that built
# nothing, signs, and deletes it; CI does the same with a certificate made
# for the run (tools/make-signing-cert.sh).
#   tools/sign-keychain.sh import <keychain>
#       a new keychain at that path holding the .p12 in NUSHI_SIGN_P12
#       (base64) under the password in NUSHI_SIGN_P12_PASSWORD, its key
#       usable by codesign only and not exportable. Prints sha1=<hex> (the
#       identity's, which codesign signs with) and sha256=<hex> (the
#       certificate's), for $GITHUB_OUTPUT. Nothing secret is printed.
#   tools/sign-keychain.sh check <keychain> <sha1>
#       says how many code-signing identities the keychain has and how many
#       macOS counts valid, then signs a copy of /usr/bin/true with the
#       identity of that SHA-1 as codesign is run to sign the app, and fails
#       saying why when it can't. import ends with it; the sign step starts
#       with it, so a keychain locked or out of reach between the steps
#       shows there.
#   tools/sign-keychain.sh delete <keychain>
#       that keychain locked, off the keychain list and deleted, if it is
#       there.
# security import takes a .p12's password only as an argument, where the
# process list shows it. So the .p12 is opened by openssl, which reads the
# password from its environment, and wrapped again under a password made
# for this run, which is the one that argument shows; the key passes
# between the two openssl processes through a pipe, never unencrypted on
# disk. The keychain's own password, made here and kept nowhere, is an
# argument too. What is left: a process of the same user on the runner,
# while this runs, could read the environment or those arguments; the sign
# job's runner is a fresh one that runs no build.
set -eu
fail() { echo "sign-keychain: $*" >&2; exit 1; }
[ $# -ge 2 ] || fail "usage: tools/sign-keychain.sh import|check|delete <keychain> [<sha1>]"
kc=$2
# The system's openssl (LibreSSL), not whatever is first on PATH: it is Apple's,
# on every Mac, and reads a .p12 from OpenSSL 3 or 4 (AES) and from
# LibreSSL (3DES and RC2), where OpenSSL 3 needs its legacy provider for
# the last.
openssl=/usr/bin/openssl

# listed prints the user's keychain list, a path a line.
listed() { security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//'; }

# relist sets the user's keychain list to the keychain $kc (when $1 is
# "add") and every keychain on it now but $kc, in their order.
relist() {
  mode=${1:-}
  set --
  [ "$mode" != add ] || set -- "$kc"
  while IFS= read -r k; do
    [ -z "$k" ] || [ "$k" = "$kc" ] || [ "$k" = "$real" ] || set -- "$@" "$k"
  done <<EOF
$(listed)
EOF
  security list-keychains -d user -s "$@"
}

# check is the check subcommand, for import's end too.
check() {
  ids=$(security find-identity -p codesigning "$kc" 2>&1) || true
  total=$(printf '%s\n' "$ids" | sed -n 's/^ *\([0-9][0-9]*\) identities found.*/\1/p' | head -n 1)
  valid=$(printf '%s\n' "$ids" | sed -n 's/^ *\([0-9][0-9]*\) valid identities found.*/\1/p' | head -n 1)
  echo "sign-keychain: code-signing identities in the keychain: ${total:-0}, valid to macOS: ${valid:-0}" >&2
  printf '%s\n' "$ids" | grep -qi "$1" || fail "the keychain has no identity $1 (no key for the certificate?)"
  probe=$(mktemp -d)
  cp /usr/bin/true "$probe/probe"
  if ! codesign --force --timestamp=none --keychain "$kc" --sign "$1" "$probe/probe" 2>"$probe/err"; then
    why=$(cat "$probe/err")
    rm -rf "$probe"
    fail "codesign can't sign with identity $1 from $kc: $why"
  fi
  rm -rf "$probe"
  echo "sign-keychain: codesign signs with identity $1" >&2
}

case $1 in
import)
  [ -n "${NUSHI_SIGN_P12:-}" ] || fail "no NUSHI_SIGN_P12"
  [ -n "${NUSHI_SIGN_P12_PASSWORD:-}" ] || fail "no NUSHI_SIGN_P12_PASSWORD"
  [ ! -e "$kc" ] || fail "$kc exists"
  umask 077
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' INT TERM HUP
  printf '%s' "$NUSHI_SIGN_P12" | base64 --decode >"$tmp/in.p12" 2>/dev/null || fail "NUSHI_SIGN_P12 isn't base64"
  NUSHI_SIGN_ONCE=$($openssl rand -hex 32)
  export NUSHI_SIGN_ONCE
  $openssl pkcs12 -in "$tmp/in.p12" -passin env:NUSHI_SIGN_P12_PASSWORD -nokeys -out "$tmp/cert.pem" 2>/dev/null ||
    fail "openssl couldn't open the .p12 (a wrong password?)"
  $openssl pkcs12 -in "$tmp/in.p12" -passin env:NUSHI_SIGN_P12_PASSWORD -nocerts -nodes 2>/dev/null |
    $openssl pkcs12 -export -inkey /dev/stdin -in "$tmp/cert.pem" -passout env:NUSHI_SIGN_ONCE -out "$tmp/sign.p12" 2>/dev/null ||
    fail "openssl couldn't wrap the key again"
  rm -f "$tmp/in.p12" "$tmp/cert.pem"
  pw=$($openssl rand -hex 32)
  security create-keychain -p "$pw" "$kc"
  security set-keychain-settings -lut 900 "$kc"
  security unlock-keychain -p "$pw" "$kc"
  real=$(cd "$(dirname "$kc")" && pwd -P)/$(basename "$kc")
  relist add
  # -x: the key can't be exported again; -T and the partition list let
  # codesign, and Apple's tools alone, use it without asking.
  security import "$tmp/sign.p12" -k "$kc" -f pkcs12 -x -T /usr/bin/codesign -P "$NUSHI_SIGN_ONCE" >/dev/null ||
    fail "security import refused the .p12"
  rm -f "$tmp/sign.p12"
  NUSHI_SIGN_ONCE=
  security set-key-partition-list -S apple-tool: -s -k "$pw" "$kc" >/dev/null 2>&1 ||
    fail "couldn't let codesign use the key"
  pw=
  security find-certificate -a -p "$kc" >"$tmp/cert.pem"
  [ "$(grep -c 'BEGIN CERTIFICATE' "$tmp/cert.pem")" = 1 ] || fail "the .p12 must hold one certificate"
  hash() { $openssl x509 -in "$tmp/cert.pem" -noout -fingerprint "-$1" | sed 's/.*=//' | tr -d ':' | tr 'A-F' 'a-f'; }
  sha1=$(hash sha1)
  sha256=$(hash sha256)
  echo "sign-keychain: the certificate's SHA-256 is $sha256" >&2
  # The certificate must come with its key: an identity codesign can use.
  check "$sha1"
  echo "sha1=$sha1"
  echo "sha256=$sha256"
  ;;
check)
  [ $# = 3 ] || fail "usage: tools/sign-keychain.sh check <keychain> <sha1>"
  printf '%s' "$3" | grep -Eqx '[0-9a-f]{40}' || fail "$3 isn't a certificate's SHA-1"
  check "$3"
  ;;
delete)
  real=$kc
  [ ! -e "$kc" ] || real=$(cd "$(dirname "$kc")" && pwd -P)/$(basename "$kc")
  if [ -e "$kc" ]; then
    security lock-keychain "$kc" 2>/dev/null || true
    security delete-keychain "$kc"
  fi
  # delete-keychain takes it off the list; one left behind (a deleted
  # file's) goes too.
  if listed | grep -Fqx -e "$kc" -e "$real"; then relist; fi
  ;;
*)
  fail "usage: tools/sign-keychain.sh import|check|delete <keychain> [<sha1>]"
  ;;
esac
