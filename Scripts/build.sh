#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

usage() {
  echo "Usage: $0 [--skip-tests]" >&2
  echo "  --skip-tests  Skip the RedactKit and Mac app tests and build directly" >&2
}

SKIP_TESTS=0
for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage; exit 2 ;;
  esac
done

APP_PATH="$ROOT/.build/DerivedData/Build/Products/Release/VeilShot.app"
EXECUTABLE="$APP_PATH/Contents/MacOS/VeilShot"
ZIP_PATH="$ROOT/dist/VeilShot-macOS-universal.zip"

run_tests() {
  swift test --package-path Packages/RedactKit
  xcodebuild -quiet \
    -project VeilShot.xcodeproj \
    -scheme VeilShotMac \
    -destination 'platform=macOS' \
    -derivedDataPath .build/Tests \
    test
}

echo "[1/4] Generating Xcode project via XcodeGen..."
xcodegen generate

# Tests use their own derived data, so they can run while the release builds.
TEST_PID=
if [[ "$SKIP_TESTS" -eq 1 ]]; then
  echo "[2/4] Skipping tests (--skip-tests)"
else
  mkdir -p .build
  echo "[2/4] Running RedactKit and Mac app tests in the background (.build/tests.log)..."
  # A child shell keeps errexit active inside the function.
  export -f run_tests
  bash -euo pipefail -c run_tests > .build/tests.log 2>&1 &
  TEST_PID=$!
  trap 'kill "$TEST_PID" 2>/dev/null || true' EXIT
fi

echo "[3/4] Building VeilShot.app (Universal Release, ad-hoc signed) and checking iOS..."
xcodebuild -quiet \
  -project VeilShot.xcodeproj \
  -scheme VeilShotMac \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath .build/DerivedData \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  build
# Unsigned, so this only proves that the iOS app and share extension compile.
xcodebuild -quiet \
  -project VeilShot.xcodeproj \
  -scheme VeilShotIOS \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/iOS \
  CODE_SIGNING_ALLOWED=NO \
  build

if [[ -n "$TEST_PID" ]]; then
  if ! wait "$TEST_PID"; then
    trap - EXIT
    cat .build/tests.log >&2
    echo "Tests failed. Nothing was packaged." >&2
    exit 1
  fi
  trap - EXIT
  grep -E 'Executed [0-9]+ tests' .build/tests.log | tail -n 1 || true
  echo "Tests passed"
fi

echo "[4/4] Verifying and packaging VeilShot.app..."
ARCHITECTURES="$(xcrun lipo -archs "$EXECUTABLE")"
case "$ARCHITECTURES" in
  "arm64 x86_64"|"x86_64 arm64") echo "Verified architectures: $ARCHITECTURES" ;;
  *) echo "Expected arm64 and x86_64, found: $ARCHITECTURES" >&2; exit 1 ;;
esac
codesign --verify --deep --strict "$APP_PATH"

mkdir -p "$(dirname "$ZIP_PATH")"
PACKAGE_DIR="$(mktemp -d "$ROOT/dist/.veilshot-package.XXXXXX")"
trap 'rm -rf "$PACKAGE_DIR"' EXIT
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$PACKAGE_DIR/VeilShot.zip"
mv -f "$PACKAGE_DIR/VeilShot.zip" "$ZIP_PATH"
echo "[✓] Packaged: $ZIP_PATH"
