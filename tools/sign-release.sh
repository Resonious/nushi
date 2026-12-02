#!/bin/sh
# Signs a release's Mac app with Nushi's certificate (ADR 0055's 2026-12-02
# amendment), in its zip: <dist>/Nushi-X.Y.Z.zip, as the build job made it
# (ad hoc), is unpacked, signed inside out by tools/sign-app.sh with the
# identity NUSHI_SIGN (its SHA-1) from the keychain file NUSHI_SIGN_KEYCHAIN,
# checked against the certificate's SHA-256 NUSHI_SIGN_SHA256 and, when it
# is there, against packaging/signing-cert.sha256 (NUSHI_SIGN_FINGERPRINT
# names another file, for CI's certificate of the run), zipped again in its
# place as tools/release.sh zips it, with its .sha256 written again (what the
# casks take), and the new zip unpacked and checked once more. Only
# codesign, ditto, plutil and shasum: the sign job runs it with no build.
# Usage: tools/sign-release.sh X.Y.Z[-suffix] <dist folder>
set -eu
fail() { echo "sign-release: $*" >&2; exit 1; }
[ $# = 2 ] || fail "usage: tools/sign-release.sh X.Y.Z[-suffix] <dist folder>"
version=$1
dist=$2
here=$(cd "$(dirname "$0")" && pwd)
# Each value has the one shape it can have, whoever set it.
printf '%s' "$version" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?' || fail "$version isn't a version"
zip=Nushi-$version.zip
[ -f "$dist/$zip" ] || fail "no $dist/$zip"
printf '%s' "${NUSHI_SIGN:-}" | grep -Eqx '[0-9a-f]{40}' || fail "NUSHI_SIGN isn't a certificate's SHA-1"
printf '%s' "${NUSHI_SIGN_SHA256:-}" | grep -Eqx '[0-9a-f]{64}' || fail "NUSHI_SIGN_SHA256 isn't a SHA-256"
[ -f "${NUSHI_SIGN_KEYCHAIN:-}" ] || fail "NUSHI_SIGN_KEYCHAIN isn't a keychain file"
committed=${NUSHI_SIGN_FINGERPRINT:-$here/../packaging/signing-cert.sha256}
if [ -f "$committed" ]; then
  [ "$(tr -d ' :\n' <"$committed" | tr 'A-F' 'a-f')" = "$NUSHI_SIGN_SHA256" ] ||
    fail "the certificate (SHA-256 $NUSHI_SIGN_SHA256) isn't the one $committed names: a new certificate's fingerprint is committed with it"
  echo "sign-release: the certificate is the one $(basename "$committed") names"
else
  echo "sign-release: no $(basename "$committed"), so the certificate isn't compared with a committed fingerprint"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/in" "$tmp/out"
ditto -x -k "$dist/$zip" "$tmp/in"
[ -d "$tmp/in/Nushi.app" ] || fail "$zip holds no Nushi.app"
"$here/sign-keychain.sh" check "$NUSHI_SIGN_KEYCHAIN" "$NUSHI_SIGN"
NUSHI_SIGN_SHA256=$NUSHI_SIGN_SHA256 "$here/sign-app.sh" "$tmp/in/Nushi.app" "$NUSHI_SIGN" "$NUSHI_SIGN_KEYCHAIN"
ditto -c -k --keepParent "$tmp/in/Nushi.app" "$dist/$zip"
(cd "$dist" && shasum -a 256 "$zip" >"$zip.sha256")
ditto -x -k "$dist/$zip" "$tmp/out"
NUSHI_SIGN_SHA256=$NUSHI_SIGN_SHA256 "$here/check-bundle.sh" "$tmp/out/Nushi.app"
echo "sign-release: $dist/$zip is signed; $(cat "$dist/$zip.sha256")"
