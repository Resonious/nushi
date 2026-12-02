#!/bin/sh
# Signs a packaged Nushi.app inside out, each part before what holds it
# (the frameworks, the daemon's helper app, then the app), so none relies on
# --deep; then checks it (tools/check-bundle.sh, which with
# NUSHI_SIGN_SHA256 also checks the certificate). No hardened runtime: it is
# for notarization, which a self-signed release doesn't get (ADR 0055). Only
# codesign, plutil and shasum: no build tool, so the release's sign job runs
# it on a runner that built nothing. make package runs it through make sign.
# Usage: tools/sign-app.sh <Nushi.app> <identity, "-" for ad hoc> [<keychain file>]
set -eu
fail() { echo "sign-app: $*" >&2; exit 1; }
[ $# -ge 2 ] && [ $# -le 3 ] || fail "usage: tools/sign-app.sh <Nushi.app> <identity> [<keychain file>]"
app=$1
id=$2
[ -f "$app/Contents/Info.plist" ] || fail "$app isn't an app"
kc=${3:-}
sign() {
  if [ -n "$kc" ]; then
    codesign --force --timestamp=none --keychain "$kc" --sign "$id" "$1"
  else
    codesign --force --timestamp=none --sign "$id" "$1"
  fi
}
for part in "$app"/Contents/Frameworks/*.framework "$app"/Contents/Frameworks/*.dylib; do
  [ ! -e "$part" ] || sign "$part"
done
sign "$app/Contents/Helpers/Nushi Daemon.app"
sign "$app"
"$(dirname "$0")/check-bundle.sh" "$app"
