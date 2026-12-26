#!/bin/bash
# Compile Lumen en Release et l'installe dans Applications. Argument facultatif : une app déjà compilée.
set -euo pipefail
cd "$(dirname "$0")/.."
target=/Applications/Lumen.app
app="${1:-}"
if pgrep -f "^$target/Contents/MacOS/" >/dev/null; then echo "Quittez Lumen avant de l'installer."; exit 1; fi
if [ -e "$target" ] && [ "$(defaults read "$target/Contents/Info" CFBundleIdentifier)" != local.lumen.Lumen ]; then
  echo "Une autre app nommée Lumen est déjà installée."; exit 1
fi
if [ -z "$app" ]; then
  derived="$(mktemp -d)"
  xcodegen generate -q
  xcodebuild -quiet -scheme Lumen -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" build
  app="$derived/Build/Products/Release/Lumen.app"
fi
rm -rf "$target"
ditto "$app" "$target"
codesign --verify --deep --strict "$target"
echo "Lumen est installé dans Applications."
