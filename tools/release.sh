#!/bin/sh
# Builds a release's files into dist/ (ADR 0055), as the release workflow
# does, so it can be tried here: Nushi-X.Y.Z.zip (make package, ad hoc
# signed unless NUSHI_SIGN names an identity), nushi-relay-X.Y.Z-<os>-<arch>.tar.gz
# for the Pi and a Linux box (one static binary with the phone's web app,
# make web's, built in: ADR 0113), nushi-X.Y.Z-linux-<arch>.tar.gz
# (make package-linux, the Linux app under nushi/, for this machine's
# architecture: Flutter doesn't cross-build), and a .sha256 beside each.
# Usage: tools/release.sh X.Y.Z[-suffix] [app] [relay] [linux] [sign]
# Without parts, those this machine builds: app and relay on a Mac, relay
# and linux on Linux. The workflow builds each in a job of its own (the
# app on macOS, the rest on Linux, the Linux app on each architecture).
# sign signs the app the app part built again, with the certificate the
# release workflow imports once the build is done (ADR 0055's 2026-12-02
# amendment): NUSHI_SIGN and NUSHI_SIGN_KEYCHAIN name it (as
# tools/sign-keychain.sh prints them), NUSHI_SIGN_SHA256 is its SHA-256,
# which packaging/signing-cert.sha256 must hold when it is there
# (NUSHI_SIGN_FINGERPRINT names another file, for CI's certificate of the
# run); then writes the zip again and checks what is in it.
set -eu
version=${1:-}
if ! printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$'; then
  echo "usage: tools/release.sh X.Y.Z[-suffix] [app] [relay] [linux]" >&2
  exit 2
fi
shift
if [ "$(uname -s)" = Linux ]; then
  parts=${*:-relay linux}
else
  parts=${*:-app relay}
fi
for part in $parts; do
  case $part in
  app | relay | linux | sign) ;;
  *)
    echo "tools/release.sh: no part $part (app, relay, linux, sign)" >&2
    exit 2
    ;;
  esac
done
cd "$(dirname "$0")/.."
# Tarballs owned by root, without macOS's metadata: unpacked as root on a
# Pi, the files are root's, not the building account's uid. GNU tar (Linux)
# and bsdtar (macOS) say it differently.
tgz() {
  if tar --version 2>/dev/null | grep -q GNU; then
    tar --owner=root:0 --group=root:0 -czf "$@"
  else
    tar --uid 0 --gid 0 --uname root --gname root --no-mac-metadata -czf "$@"
  fi
}
app=app/build/macos/Build/Products/Release/Nushi.app
zip_app() { ditto -c -k --keepParent "$app" "dist/Nushi-$version.zip"; }
rm -rf dist
mkdir dist

for part in $parts; do
  case $part in
  app)
    make package NUSHI_VERSION="$version" NUSHI_SIGN="${NUSHI_SIGN:--}"
    zip_app
    ;;
  sign)
    fail() { echo "tools/release.sh: $*" >&2; exit 1; }
    [ "${NUSHI_SIGN:--}" != - ] && [ -n "${NUSHI_SIGN_SHA256:-}" ] || fail "sign needs NUSHI_SIGN and NUSHI_SIGN_SHA256"
    [ -d "$app" ] || fail "no $app to sign (the app part builds it)"
    want=$(printf '%s' "$NUSHI_SIGN_SHA256" | tr 'A-F' 'a-f')
    committed=${NUSHI_SIGN_FINGERPRINT:-packaging/signing-cert.sha256}
    if [ -f "$committed" ]; then
      [ "$(tr -d ' :\n' <"$committed" | tr 'A-F' 'a-f')" = "$want" ] ||
        fail "the certificate (SHA-256 $want) isn't the one $committed names: a new certificate's fingerprint is committed with it"
      echo "tools/release.sh: the certificate is the one $committed names"
    else
      echo "tools/release.sh: no $committed, so the certificate isn't compared with a committed fingerprint"
    fi
    NUSHI_SIGN_SHA256=$want make sign
    zip_app
    # What ships, unpacked and checked again.
    out=$(mktemp -d)
    ditto -x -k "dist/Nushi-$version.zip" "$out"
    NUSHI_SIGN_SHA256=$want tools/check-bundle.sh "$out/Nushi.app"
    rm -rf "$out"
    ;;
  relay)
    # The web app goes into the folder the relay embeds (cmd/nushi-relay/web,
    # which the repository keeps empty), for these builds only.
    make web
    git clean -qfdx cmd/nushi-relay/web
    cp -R app/build/web/. cmd/nushi-relay/web/
    test -f cmd/nushi-relay/web/index.html
    for target in linux/arm64 linux/amd64; do
      os=${target%/*}
      arch=${target#*/}
      out=dist/relay-$os-$arch
      mkdir "$out"
      CGO_ENABLED=0 GOOS=$os GOARCH=$arch go build -trimpath -ldflags "-s -w -X main.version=$version" \
        -o "$out/nushi-relay" ./cmd/nushi-relay
      tgz "dist/nushi-relay-$version-$os-$arch.tar.gz" -C "$out" nushi-relay
      rm -rf "$out"
    done
    git clean -qfdx cmd/nushi-relay/web
    ;;
  linux)
    make package-linux NUSHI_VERSION="$version"
    tgz "dist/nushi-$version-linux-$(go env GOARCH).tar.gz" -C app/build/linux nushi
    ;;
  esac
done

cd dist
for f in *; do
  shasum -a 256 "$f" >"$f.sha256"
done
ls -l
