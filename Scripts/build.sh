#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test --package-path Packages/RedactKit
xcodegen generate
xcodebuild -quiet -project VeilShot.xcodeproj -scheme VeilShotMac -destination 'platform=macOS' -derivedDataPath build/Mac test
xcodebuild -quiet -project VeilShot.xcodeproj -scheme VeilShotMac -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build/Mac ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
app=build/Mac/Build/Products/Release/VeilShot.app
lipo "$app/Contents/MacOS/VeilShot" -verify_arch arm64
lipo "$app/Contents/MacOS/VeilShot" -verify_arch x86_64
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" build/VeilShot.zip
xcodebuild -quiet -project VeilShot.xcodeproj -scheme VeilShotIOS -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/iOS CODE_SIGNING_ALLOWED=NO build
