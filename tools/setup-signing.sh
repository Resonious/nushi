#!/bin/sh
# Sets up release signing in one go, for a maintainer who keeps secrets in
# 1Password (docs/development.md's Signing): makes a password in a new
# 1Password item, makes the certificate with it (tools/make-signing-cert.sh),
# attaches the .p12 to that item, and sets the repository's two secrets from
# them (NUSHI_SIGN_P12, NUSHI_SIGN_P12_PASSWORD). Nothing secret is printed,
# put on a command line or left on disk: the password goes from op to the
# programs that need it through pipes, and the .p12 lives in a private
# temporary folder removed on exit.
# Needs op (signed in) and gh (signed in, with access to the repository).
# Usage: tools/setup-signing.sh
#   NUSHI_OP_VAULT  the 1Password vault (default: Private)
#   NUSHI_OP_ITEM   the item's title (default: Nushi release signing)
#   NUSHI_REPO      the repository (default: afrase/nushi)
set -eu
fail() { echo "setup-signing: $*" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)
vault=${NUSHI_OP_VAULT:-Private}
title=${NUSHI_OP_ITEM:-Nushi release signing}
repo=${NUSHI_REPO:-afrase/nushi}
fingerprint=$here/../packaging/signing-cert.sha256

command -v op >/dev/null || fail "no op (the 1Password CLI)"
command -v gh >/dev/null || fail "no gh"
command -v python3 >/dev/null || fail "no python3"
op whoami >/dev/null 2>&1 || fail "op isn't signed in: run 'op signin' (or turn on the app's CLI integration)"
gh auth status >/dev/null 2>&1 || fail "gh isn't signed in: run 'gh auth login'"
[ ! -e "$fingerprint" ] || fail "$fingerprint exists: a certificate was made already (remove the file to make a new one)"
if op item get "$title" --vault "$vault" >/dev/null 2>&1; then
  fail "1Password already has \"$title\" in $vault: rename or remove it, or set NUSHI_OP_ITEM"
fi

umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP
p12=$tmp/nushi-signing.p12

echo "1. A password, in a new 1Password item \"$title\" ($vault)"
# The item's JSON holds the password: it goes to python through a pipe,
# which prints the id alone.
id=$(op item create --category=Password --title="$title" --vault="$vault" \
  --generate-password='letters,digits,40' --format=json |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["id"])') ||
  fail "op couldn't create the item"
[ -n "$id" ] || fail "op gave no item id"
secret="op://$vault/$id/password"

echo "2. The certificate"
op read --no-newline "$secret" | "$here/make-signing-cert.sh" "$p12" "$fingerprint" ||
  fail "the certificate wasn't made (the 1Password item \"$title\" was: remove it before trying again)"
sha=$(cat "$fingerprint")

echo "3. The .p12, attached to the 1Password item"
op item edit "$id" --vault "$vault" "nushi-signing.p12[file]=$p12" "certificate sha256[text]=$sha" >/dev/null ||
  fail "op couldn't attach the .p12 (it is gone with this run: remove the item and $fingerprint, then run again)"

echo "4. The repository's secrets ($repo)"
base64 -i "$p12" | gh secret set NUSHI_SIGN_P12 --repo "$repo" >/dev/null ||
  fail "gh couldn't set NUSHI_SIGN_P12 (the .p12 is in 1Password: see docs/development.md's Signing to set it by hand)"
op read --no-newline "$secret" | gh secret set NUSHI_SIGN_P12_PASSWORD --repo "$repo" >/dev/null ||
  fail "gh couldn't set NUSHI_SIGN_P12_PASSWORD"
gh secret list --repo "$repo" | grep -c '^NUSHI_SIGN_P12' | grep -q '^2$' ||
  fail "the repository doesn't list both secrets"

echo
echo "Done. The certificate's SHA-256, also in $fingerprint and on the 1Password item:"
echo "  $sha"
echo "Left to do: commit packaging/signing-cert.sha256 and cut a release."
