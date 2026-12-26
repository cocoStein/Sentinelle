#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  if [[ -d /Applications/Xcode-27.2.app/Contents/Developer ]]; then
    export DEVELOPER_DIR="/Applications/Xcode-27.2.app/Contents/Developer"
  else
    export DEVELOPER_DIR="/Library/Developer/CommandLineTools"
  fi
fi

swift build -c release --product MacMotionGuard

APP="$ROOT/dist/Sentinelle.app"
rm -rf "$APP" "$ROOT/dist/MacMotionGuard.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/.build/release/MacMotionGuard" "$APP/Contents/MacOS/Sentinelle"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
chmod +x "$APP/Contents/MacOS/Sentinelle"
codesign --force --sign - --identifier local.sentinelle.app "$APP"

# macOS 27 MenuBarAgent resolves status items for apps in /Applications.
INSTALL="/Applications/Sentinelle.app"
rm -rf "$INSTALL"
cp -R "$APP" "$INSTALL"
codesign --force --sign - --identifier local.sentinelle.app "$INSTALL"

echo "Built $APP"
echo "Installed $INSTALL"
