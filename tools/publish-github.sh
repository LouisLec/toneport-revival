#!/bin/sh
# Explicit maintainer command; never called by the app, installer or CI.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
VERSION=0.5.0
TAG=v$VERSION
REPO=LouisLec/toneport-revival
MODE=${1:---publish}
fail() { printf '%s\n' "$*" >&2; exit 1; }
case "$MODE" in
  --help) printf '%s\n' 'Usage: sh tools/publish-github.sh [--check|--publish]' 'Requires a clean committed main branch and a matching make package build.' '--check validates locally and prepares release files without contacting GitHub.' '--publish additionally creates the public LouisLec/toneport-revival repository if absent, pushes main and v0.5.0, and publishes an experimental prerelease.'; exit 0 ;;
  --check|--publish) ;;
  *) fail 'Unknown argument; use --help.' ;;
esac
[ "$#" -le 1 ] || fail 'Use at most one argument.'
for tool in git python3 pkgutil shasum lipo codesign; do command -v "$tool" >/dev/null || fail "Missing command: $tool"; done
[ "$(git branch --show-current)" = main ] || fail 'Switch to the main branch before publishing.'
[ -z "$(git status --porcelain)" ] || fail 'Commit or otherwise resolve all working-tree changes first. No files are automatically committed.'
COMMIT=$(git rev-parse HEAD)
if git rev-parse --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  [ "$(git rev-parse "$TAG^{commit}")" = "$COMMIT" ] || fail "$TAG already points to another commit; it will not be replaced."
fi
ORIGIN=$(git remote get-url origin 2>/dev/null || true)
case "$ORIGIN" in
  ''|https://github.com/LouisLec/toneport-revival|https://github.com/LouisLec/toneport-revival.git|git@github.com:LouisLec/toneport-revival.git|ssh://git@github.com/LouisLec/toneport-revival.git) ;;
  *) fail 'origin does not match LouisLec/toneport-revival; refusing to change it.' ;;
esac
# A separate push URL could silently redirect publication.
if [ -n "$ORIGIN" ]; then
  [ "$(git remote get-url --push origin)" = "$ORIGIN" ] || fail 'origin has a separate push URL; inspect the Git configuration first.'
fi
PKG="$ROOT/build/TonePort-Revival.pkg"
NOTES="$ROOT/release/NOTES-$TAG.md"
[ -f "$PKG" ] && [ -f "$NOTES" ] || fail 'Build the package and add release notes first.'
TMP=$(mktemp -d "${TMPDIR:-/tmp}/toneport-publish.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
pkgutil --expand-full "$PKG" "$TMP/package"
# Compare packaged corresponding source against committed bytes, not timestamps.
python3 - "$TMP/package" "$VERSION" <<'PY'
import pathlib, plistlib, subprocess, sys, xml.etree.ElementTree as ET
package = pathlib.Path(sys.argv[1])
version = sys.argv[2]
def fail(message):
    raise SystemExit(message)
if ET.parse(package / 'PackageInfo').getroot().get('version') != version:
    fail('Package version differs from release; run make package.')
payload = package / 'Payload'
for path in ('Applications/TonePort Revival.app/Contents/MacOS/TonePort Revival',
             'Library/Audio/Plug-Ins/HAL/TonePortRevival.driver/Contents/MacOS/TonePortRevival',
             'Library/Application Support/TonePort Revival/toneport-service'):
    executable = payload / path
    if subprocess.check_output(['lipo', '-archs', str(executable)], text=True).strip() != 'arm64':
        fail('Expected an Apple Silicon executable: ' + path)
    subprocess.run(['codesign', '--verify', '--strict', str(executable)], check=True)
for path in ('Applications/TonePort Revival.app/Contents/Info.plist',
             'Library/Audio/Plug-Ins/HAL/TonePortRevival.driver/Contents/Info.plist'):
    with (payload / path).open('rb') as stream:
        if plistlib.load(stream).get('CFBundleShortVersionString') != version:
            fail('Packaged bundle version differs from release: ' + path)
source = payload / 'Library/Application Support/TonePort Revival/Source'
dirs = {'src', 'service', 'driver', 'app', 'include', 'tests', 'tools', 'packaging', 'LICENSES'}
roots = {'Makefile', 'LICENSE', 'NOTICE', 'README.md'}
tracked = subprocess.check_output(['git', 'ls-tree', '-r', '-z', '--name-only', 'HEAD']).decode().split('\0')
expected = {p for p in tracked if p and (p in roots or p.split('/')[0] in dirs)}
actual = {str(p.relative_to(source)) for p in source.rglob('*') if p.is_file()}
if actual != expected:
    fail('Packaged source file list differs from HEAD. Rebuild after committing all source changes.')
for path in sorted(expected):
    if (source / path).read_bytes() != subprocess.check_output(['git', 'show', 'HEAD:' + path]):
        fail('Packaged source differs from HEAD: ' + path + '. Run make package again.')
print('Package version and corresponding source match HEAD.')
PY
OUT="$ROOT/build/release-$TAG"
mkdir -p "$OUT"
cp "$PKG" "$OUT/TonePort-Revival-$VERSION-arm64.pkg"
git archive --format=tar.gz --prefix="toneport-revival-$VERSION/" --output="$OUT/toneport-revival-$VERSION-source.tar.gz" HEAD
(cd "$OUT" && shasum -a 256 "TonePort-Revival-$VERSION-arm64.pkg" "toneport-revival-$VERSION-source.tar.gz" > SHA256SUMS)
printf 'Prepared %s at commit %s\n' "$OUT" "$COMMIT"
[ "$MODE" = --publish ] || exit 0
command -v gh >/dev/null || fail 'Install GitHub CLI (gh) before publishing.'
ACCOUNT=$(gh api user --jq .login) || fail 'Could not reach or authenticate to GitHub. Check the network and gh auth login; no diagnosis of the stored token was made.'
[ "$ACCOUNT" = LouisLec ] || fail 'The active GitHub account must be LouisLec.'
if gh repo view "$REPO" --json nameWithOwner,isPrivate > "$TMP/repo.json" 2>/dev/null; then
  python3 - "$TMP/repo.json" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    repo = json.load(stream)
if repo['nameWithOwner'].lower() != 'louislec/toneport-revival' or repo['isPrivate']:
    raise SystemExit('Existing repository must be the intended public repository; visibility is never changed automatically.')
PY
else
  gh repo create "$REPO" --public --description 'Experimental independent macOS software for the original Line 6 TonePort UX2' || fail 'Repository creation failed. Check connectivity, permissions and whether it already exists.'
fi
[ -n "$ORIGIN" ] || git remote add origin "https://github.com/$REPO.git"
git ls-remote --tags origin "refs/tags/$TAG" "refs/tags/$TAG^{}" > "$TMP/tags"
python3 - "$TMP/tags" "$COMMIT" <<'PY'
import sys
with open(sys.argv[1]) as stream:
    tags = [line.split() for line in stream if line.strip()]
if tags:
    peeled = next((sha for sha, ref in tags if ref.endswith('^{}')), tags[0][0])
    if peeled != sys.argv[2]:
        raise SystemExit('Remote release tag points elsewhere; refusing to replace it.')
PY
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  fail 'This release already exists. Inspect it manually; existing releases and assets are never overwritten.'
fi
git push --set-upstream origin HEAD:refs/heads/main
if ! git rev-parse --verify "refs/tags/$TAG" >/dev/null 2>&1; then
  git tag -a "$TAG" -m "TonePort Revival $VERSION experimental prerelease" "$COMMIT"
fi
git push origin "refs/tags/$TAG"
gh release create "$TAG" --repo "$REPO" --verify-tag --prerelease \
  --title "TonePort Revival $VERSION — experimental" --notes-file "$NOTES" \
  "$OUT/TonePort-Revival-$VERSION-arm64.pkg" \
  "$OUT/toneport-revival-$VERSION-source.tar.gz" "$OUT/SHA256SUMS"
gh release view "$TAG" --repo "$REPO" --json url --jq .url
