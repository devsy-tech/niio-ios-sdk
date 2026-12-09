#!/usr/bin/env bash
# Builds the demo app for real iPhones without signing it, packed as an .ipa.
# Sideloadly or AltStore sign it with a free Apple ID and install it (it then
# runs for 7 days; push notifications need a paid account and won't arrive).
#   scripts/build-unsigned-ipa.sh <output .ipa>     (after `xcodegen generate` in Demo/)
set -euo pipefail
out="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="${RUNNER_TEMP:-/tmp}/niio-ipa"
rm -rf "$work"
mkdir -p "$work/Payload"

cd "$root/Demo"
"$root/scripts/annotate-errors.sh" xcodebuild build -project NiioDemo.xcodeproj -scheme NiioDemo \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$work/build" -quiet \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" ${MARKETING_VERSION:+MARKETING_VERSION=$MARKETING_VERSION}

cp -R "$work/build/Build/Products/Release-iphoneos/NiioDemo.app" "$work/Payload/"
(cd "$work" && zip -qry "$out" Payload)
echo "Unsigned iPhone build: $out ($(du -h "$out" | cut -f1))"
