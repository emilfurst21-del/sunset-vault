#!/bin/zsh
# Builds the app, signs it with the free "Sunset Vault" certificate and makes a zip in dist/.
# Use: scripts/release.sh 0.1 [install]
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
VERSION=$1
OUT=$PWD/build
mkdir -p "$OUT"
xcodebuild -project SunsetVault.xcodeproj -scheme SunsetVault -configuration Release -derivedDataPath "$OUT" \
  MARKETING_VERSION=$VERSION CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD) build > "$OUT/log" 2>&1 || { grep "error:" "$OUT/log"; exit 1 }
APP="$OUT/Build/Products/Release/Sunset Vault.app"
ID=$(security find-identity -p codesigning | awk '/"Sunset Vault"/{print $2; exit}')
codesign --force --options runtime --entitlements SunsetVault.entitlements --sign "${ID:--}" "$APP"
codesign --verify --strict "$APP"
# The released app must have no network access and no demo shortcuts.
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "network" && { echo "Network access found, stopping"; exit 1 }
strings "$APP/Contents/MacOS/Sunset Vault" | grep -q -- "-snapshots" && { echo "Demo code found, stopping"; exit 1 }
mkdir -p dist
ditto -c -k --keepParent "$APP" "dist/Sunset-Vault-$VERSION.zip"
echo "dist/Sunset-Vault-$VERSION.zip"
if [[ "$2" == install ]]; then
  osascript -e 'quit app id "app.sunsetvault.mac"' 2>/dev/null || true
  rm -rf "/Applications/Sunset Vault.app"
  ditto "$APP" "/Applications/Sunset Vault.app"
  echo "Installed in Applications"
fi
