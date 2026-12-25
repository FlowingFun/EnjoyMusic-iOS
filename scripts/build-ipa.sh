#!/usr/bin/env bash
set -euo pipefail

# Build an unsigned EnjoyMusic.ipa ready for BariStore / SideStore / AltStore sideloading.
# No paid Apple Developer account required.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/EnjoyMusic.xcodeproj"
SCHEME="EnjoyMusic"
OUT_DIR="$ROOT/build"
ARCHIVE_PATH="$OUT_DIR/EnjoyMusic.xcarchive"
PAYLOAD_DIR="$OUT_DIR/Payload"
IPA_PATH="$OUT_DIR/EnjoyMusic.ipa"

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "错误：未检测到 Xcode。请先安装 Xcode 并执行：" >&2
  echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
  exit 1
fi

VERSION="${1:-$(awk -F' = ' '/MARKETING_VERSION/{gsub(/;/,"",$2); print $2; exit}' "$PROJECT/project.pbxproj")}"
BUILD_NUM="${2:-$(date +%Y%m%d%H)}"
API_BASE_URL="${ENJOYMUSIC_API_BASE_URL:-}"

echo "==> 构建 EnjoyMusic v${VERSION} (build ${BUILD_NUM}) ..."
rm -rf "$ARCHIVE_PATH" "$PAYLOAD_DIR" "$IPA_PATH"
mkdir -p "$OUT_DIR"

EXTRA_ARGS=()
if [ -n "$API_BASE_URL" ]; then
  EXTRA_ARGS+=("ENJOYMUSIC_API_BASE_URL=$API_BASE_URL")
fi

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE_PATH" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$BUILD_NUM" \
  ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"} \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  AD_HOC_CODE_SIGNING_ALLOWED=NO \
  archive

APP_PATH="$ARCHIVE_PATH/Products/Applications/EnjoyMusic.app"
if [ ! -d "$APP_PATH" ]; then
  echo "错误：未在归档产物中找到 EnjoyMusic.app" >&2
  exit 1
fi

mkdir -p "$PAYLOAD_DIR"
cp -R "$APP_PATH" "$PAYLOAD_DIR/EnjoyMusic.app"

# Remove any stale code signature so BariStore / SideStore signs cleanly with free Apple ID.
rm -rf "$PAYLOAD_DIR/EnjoyMusic.app/_CodeSignature"

(cd "$OUT_DIR" && zip -qry "$IPA_PATH" Payload)
rm -rf "$PAYLOAD_DIR"

SIZE=$(stat -f%z "$IPA_PATH")
SHA=$(shasum -a 256 "$IPA_PATH" | awk '{print $1}')

echo ""
echo "✅ 无签名 IPA 构建完成："
echo "   文件：$IPA_PATH"
echo "   版本：v${VERSION} (${BUILD_NUM})"
echo "   大小：${SIZE} bytes"
echo "   SHA256：${SHA}"
