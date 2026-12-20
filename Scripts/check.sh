#!/bin/bash
# Test the app and verify a local, ad hoc signed universal build.
set -euo pipefail
cd "$(dirname "$0")/.."

project=(-project InputPause.xcodeproj -scheme InputPause -derivedDataPath build/DerivedData)
xcodebuild "${project[@]}" -destination "platform=macOS,arch=$(uname -m)" -configuration Debug test
xcodebuild "${project[@]}" -destination 'generic/platform=macOS' -configuration Release build

app="build/DerivedData/Build/Products/Release/Input Pause.app"
info="$app/Contents/Info.plist"
resources="$app/Contents/Resources"
codesign --verify --strict --deep --verbose=2 "$app"
binary="$app/Contents/MacOS/Input Pause"
for arch in arm64 x86_64; do
    lipo -archs "$binary" | grep -qw "$arch"
done
if otool -L "$binary" | grep -q 'StoreKit.framework'; then
    echo "Unexpected dependency on a payment framework." >&2
    exit 1
fi
plutil -lint "$info" "$resources/PrivacyInfo.xcprivacy"
test "$(plutil -extract CFBundleIdentifier raw "$info")" = org.example.InputPause
test "$(plutil -extract LSUIElement raw -expect bool "$info")" = true
for language in de en; do
    plutil -lint "$resources/$language.lproj/"{Localizable,Extended}.strings
done
for file in AppIcon.icns Assets.car Lock.wav Unlock.wav; do
    test -s "$resources/$file"
done
grep -q 'Version 3, 29 June 2007' LICENSE
grep -qx 'SPDX-License-Identifier: GPL-3.0-only' NOTICE
grep -qx 'MIT License' NOTICE
for file in LICENSE NOTICE Docs/Datenschutz.md Docs/Privacy.md; do
    cmp "$file" "$resources/${file##*/}"
done
printf 'Verified %s/%s\n' "$PWD" "$app"
