#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
if [[ -z "$VERSION" ]]; then
  echo "error: VERSION file is empty" >&2
  exit 1
fi

TAG="v${VERSION}"
DIST="$ROOT/dist"
BUILD_DIR="$ROOT/build/release"
APP_NAME="BoseCtl.app"
ZIP_NAME="BoseCtl-${TAG}-macos-arm64.zip"

echo "==> Generating Xcode project"
xcodegen generate

echo "==> Building Release (${TAG})"
rm -rf "$BUILD_DIR" "$DIST"
mkdir -p "$DIST"

SIGN_ARGS=()
if [[ -f "$ROOT/Config/Local.xcconfig" ]]; then
  echo "    Using Config/Local.xcconfig signing settings"
  SIGN_ARGS=(-allowProvisioningUpdates)
else
  echo "    No Config/Local.xcconfig found; building unsigned"
  SIGN_ARGS=(CODE_SIGNING_ALLOWED=NO)
fi

xcodebuild \
  -project "$ROOT/BoseCtl.xcodeproj" \
  -scheme BoseCtl \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "$BUILD_DIR" \
  MARKETING_VERSION="$VERSION" \
  ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} \
  build

APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME"
if [[ ! -d "$APP_PATH" ]]; then
  echo "error: built app not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Packaging $ZIP_NAME"
ditto -c -k --keepParent "$APP_PATH" "$DIST/$ZIP_NAME"
(cd "$DIST" && shasum -a 256 "$ZIP_NAME" > SHA256SUMS)
cat "$DIST/SHA256SUMS"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "==> Dry run complete. Artifacts written to $DIST"
  exit 0
fi

echo "==> Tagging and publishing GitHub Release $TAG"
if ! git rev-parse "$TAG" >/dev/null 2>&1; then
  git tag -a "$TAG" -m "Release $TAG"
fi
git push origin "$TAG"
gh release create "$TAG" "$DIST/$ZIP_NAME" "$DIST/SHA256SUMS" \
  --title "BoseCtl $TAG" \
  --generate-notes
