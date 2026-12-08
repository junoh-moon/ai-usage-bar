#!/bin/bash
# AIUsageBar.app과 dmg를 만든다.
#
# 사용법: scripts/build-app.sh [버전]
#   SIGN=release   저장소에 고정된 릴리스 인증서(RELEASE_CERT_SHA1)로 서명.
#                  지정하지 않으면 ad-hoc 서명(로컬 개발용).
#   UNIVERSAL=1    arm64 + x86_64 유니버설 바이너리로 빌드
set -euo pipefail

VERSION="${1:-0.0.0-dev}"
# 릴리스 서명 인증서 "AI Usage Bar Signing" (자체 서명, 2036-12 만료)의 SHA-1.
# 업데이트 후에도 macOS 권한(TCC/키체인 접근)이 유지되려면 모든 릴리스가 이 인증서
# 하나로 서명되어야 하므로 여기에 고정한다. 인증서는 GitHub secret
# MACOS_SIGNING_P12(base64) / MACOS_SIGNING_P12_PASSWORD 로 CI에 제공된다.
RELEASE_CERT_SHA1="18893E0ED30351B602F0FE23D25B24055578DE48"
APP_NAME="AIUsageBar"
BUNDLE_ID="io.github.junoh-moon.ai-usage-bar"

cd "$(dirname "$0")/.."
DIST="dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$APP_NAME-$VERSION.dmg"

if [ "${UNIVERSAL:-0}" = "1" ]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN=".build/apple/Products/Release/$APP_NAME"
else
  swift build -c release
  BIN=".build/release/$APP_NAME"
fi

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"

if [ "${SIGN:-}" = "release" ]; then
  # designated requirement를 번들 ID + 인증서로 고정해 빌드가 바뀌어도
  # macOS가 같은 앱으로 인식하게 한다.
  codesign --force --sign "$RELEASE_CERT_SHA1" \
    --requirements "=designated => identifier \"$BUNDLE_ID\" and certificate leaf = H\"$RELEASE_CERT_SHA1\"" \
    "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated

STAGE="$DIST/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Built $DMG"
