#!/bin/bash
# Build Garlmap without an Xcode project. Usage: build.sh test|device|simulator [build number]
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
if [ "$1" = test ]; then
    swiftc -swift-version 5 -O Core/*.swift Tests/main.swift -o build/tests
    exec build/tests
elif [ "$1" = device ]; then
    sdk=iphoneos; target=arm64-apple-ios17.0
else
    sdk=iphonesimulator; target=$(uname -m)-apple-ios17.0-simulator
fi
app="build/$1/Payload/Garlmap.app"
rm -rf "build/$1"; mkdir -p "$app"
xcrun -sdk "$sdk" swiftc -target "$target" -swift-version 5 -parse-as-library -O \
    -module-name Garlmap Core/*.swift App/*.swift -o "$app/Garlmap"
cp Resources/Info.plist Resources/*.png "$app/"
plutil -replace CFBundleIdentifier -string nl.neogenetic.garlmap-mobile "$app/Info.plist"
plutil -replace CFBundleVersion -string "${2:-1}" "$app/Info.plist"
if [ "$1" = device ]; then
    plutil -convert binary1 "$app/Info.plist"
    rm -f build/Garlmap.ipa
    (cd build/device && zip -qry ../Garlmap.ipa Payload)
    lipo -info "$app/Garlmap"
else
    plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$app/Info.plist"
    codesign --force --sign - "$app"
fi
