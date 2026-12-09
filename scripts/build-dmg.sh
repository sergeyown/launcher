#!/bin/bash
# Сборка MeetDeck.app (Release, без подписи разработчика) и упаковка в DMG.
# Запуск из корня проекта:  ./scripts/build-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD=build
rm -rf "$BUILD"
xcodebuild -project MeetDeck.xcodeproj -scheme MeetDeck -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$BUILD/dd" \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM="" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build
APP="$BUILD/dd/Build/Products/Release/MeetDeck.app"
codesign --force --deep --sign - "$APP"
STAGE="$BUILD/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MeetDeck" -srcfolder "$STAGE" -ov -format UDZO "$BUILD/MeetDeck.dmg"
echo "Готово: $BUILD/MeetDeck.dmg"
