#!/usr/bin/env bash
# Build the archive-test IPA locally, without a GitHub-hosted runner or uploading the input.
set -euo pipefail

usage() { printf 'Usage: bash tools/build-archive-local.sh /absolute/path/to/Instagram460.ipa\n'; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
[[ $# -eq 1 ]] || { usage >&2; exit 2; }
[[ $(uname -s) == Darwin ]] || fail 'Run this on a Mac with full Xcode installed.'
[[ -f "$1" ]] || fail 'The input IPA file does not exist.'
input="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
root="$(cd "$(dirname "$0")/.." && pwd)"
command -v brew >/dev/null || fail 'Install Homebrew from https://brew.sh first.'
xcodebuild -version >/dev/null || fail 'Install and open full Xcode first.'
xcrun --sdk iphoneos --show-sdk-path >/dev/null || fail 'Install the iOS platform in Xcode first.'
command -v python3 >/dev/null || fail 'Install Python 3 first.'

# Fail before a long dependency installation if the provided source is not the expected app.
python3 - "$input" <<'PY'
import plistlib, sys, zipfile
from pathlib import PurePosixPath
with zipfile.ZipFile(sys.argv[1]) as ipa:
    names = ipa.namelist()
    for name in names:
        path = PurePosixPath(name)
        if path.is_absolute() or '..' in path.parts or '\\' in name:
            raise SystemExit('Unsafe archive path in input IPA.')
    roots = [n for n in names if n.startswith('Payload/') and n.endswith('.app/Info.plist') and n.count('/') == 2]
    if len(roots) != 1:
        raise SystemExit('Expected exactly one top-level app.')
    info = plistlib.loads(ipa.read(roots[0]))
    version = str(info.get('CFBundleShortVersionString', ''))
    if info.get('CFBundleIdentifier') != 'com.burbn.instagram' or version.split('.')[0] != '460':
        raise SystemExit('Expected an authorized unmodified Instagram 460 IPA with stock bundle ID.')
    if any(n.lower().endswith('/sparkle.dylib') for n in names):
        raise SystemExit('Input already contains Sparkle; use the unmodified IPA.')
    print('Input metadata verified, Instagram', version)
PY

# A fresh local build tree leaves the original checkout, existing Theos and original IPA alone.
work="$(mktemp -d "$HOME/sparkle-archive-build.XXXXXX")"
printf 'Build directory (retained for diagnostics): %s\n' "$work"
trap 'printf "Build failed at line %s; files/logs remain in %s\\n" "$LINENO" "$work" >&2' ERR
commit="$(git -C "$root" rev-parse HEAD)"
git clone --no-hardlinks "$root" "$work/source"
git -C "$work/source" checkout --detach "$commit"
cd "$work/source"
mkdir -p packages
cp "$input" packages/com.burbn.instagram.ipa

# Run native parser tests before building or modifying the IPA.
bash tests/run-archive-tests.sh

brew install ldid dpkg make autoconf automake cmake libtool meson nasm ninja pkgconf wget yasm python@3.12
export HOMEBREW_PREFIX="$(brew --prefix)"
export PATH="$(brew --prefix make)/libexec/gnubin:$HOMEBREW_PREFIX/bin:$HOMEBREW_PREFIX/sbin:$PATH"
"$(brew --prefix python@3.12)/bin/python3.12" -m venv "$work/venv"
source "$work/venv/bin/activate"
python -m pip install https://github.com/asdfzxcvbn/pyzule-rw/archive/main.zip

export THEOS="$work/theos"
git init "$THEOS"
git -C "$THEOS" remote add origin https://github.com/theos/theos.git
git -C "$THEOS" fetch --depth 1 origin 405e5c6ddb288615c030eeaedc6b265aae748285
git -C "$THEOS" checkout --detach FETCH_HEAD
git -C "$THEOS" submodule update --init --recursive
mkdir -p "$THEOS/sdks"
git clone --quiet -n --depth=1 --filter=tree:0 https://github.com/xybp888/iOS-SDKs/ "$work/ios-sdks"
git -C "$work/ios-sdks" sparse-checkout set --no-cone iPhoneOS16.2.sdk
git -C "$work/ios-sdks" checkout
cp -R "$work/ios-sdks/iPhoneOS16.2.sdk" "$THEOS/sdks/"

# Retain existing Sparkle media functionality. This can take a while on first build.
./fetch-ffmpegkit.sh
xcode_major="$(xcodebuild -version | awk 'NR==1 {split($2,a,"."); print a[1]}')"
if [[ "$xcode_major" -lt 27 ]]; then
    echo 'Keeping stock Instagram icons on older Xcode.'
    find resources -maxdepth 1 -name '*.icon' -type d -exec rm -rf {} +
fi

# Strip optional app extensions to match the earlier sideloading configuration.
# Keep the stock bundle ID; signing with the existing identity is a separate step.
./build.sh ipa --release --no-ext
shopt -s nullglob
outputs=(packages/Sparkle_*_IG_v460*.ipa)
[[ ${#outputs[@]} -eq 1 ]] || fail 'Expected exactly one Instagram 460 Sparkle output IPA.'
python3 - "${outputs[0]}" <<'PY'
import plistlib, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as ipa:
    names = ipa.namelist()
    roots = [n for n in names if n.startswith('Payload/') and n.endswith('.app/Info.plist') and n.count('/') == 2]
    if len(roots) != 1:
        raise SystemExit('Output app metadata missing.')
    info = plistlib.loads(ipa.read(roots[0]))
    if info.get('CFBundleIdentifier') != 'com.burbn.instagram' or str(info.get('CFBundleShortVersionString', '')).split('.')[0] != '460':
        raise SystemExit('Unexpected output version or bundle ID.')
    if not any(n.lower().endswith('/sparkle.dylib') for n in names):
        raise SystemExit('Sparkle dylib not found in output.')
    if any('.appex/' in n for n in names):
        raise SystemExit('Unexpected app extensions in output.')
    print('Output structure verified; device compatibility is still untested.')
PY
printf '\nUnsigned IPA: %s/%s\n' "$PWD" "${outputs[0]}"
