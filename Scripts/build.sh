#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version=1.0.102
case "$(uname -m)" in
  arm64) arch=arm64; hash=617b9463383cf9b66ec45f5c9b14c4b5a159481083b7e081cc9e38ce2e5e61e9 ;;
  x86_64) arch=amd64; hash=440860ca07e4fecbe0e236b5b02dd3348156dd8294bf87c8b0b85fbc31fe1382 ;;
  *) echo "Unsupported architecture" >&2; exit 1 ;;
esac

mkdir -p .build/vendor dist
archive="lark-cli-$version-darwin-$arch.tar.gz"
cache="$PWD/.build/vendor/$archive"
if [[ ! -f "$cache" ]]; then
    curl --fail --location --retry 3 --proto '=https' --output "$cache.part" \
        "https://github.com/larksuite/cli/releases/download/v$version/$archive"
    mv "$cache.part" "$cache"
fi
echo "$hash  $cache" | shasum -a 256 -c -

swift build -c release
binary="$(swift build -c release --show-bin-path)/LarkMac"
work="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/LarkMac.app"
contents="$app/Contents"
mkdir -p "$contents"/{MacOS,Helpers,Resources} "$work/LarkMac.iconset"
tar -xzf "$cache" -C "$work" lark-cli LICENSE
codesign --verify --strict "$work/lark-cli"
cp "$work/lark-cli" "$contents/Helpers/"
cp "$work/LICENSE" "$contents/Resources/LarkCLI-LICENSE.txt"
cp LICENSE "$contents/Resources/LICENSE.txt"
cp Resources/Info.plist "$contents/"
cp "$binary" "$contents/MacOS/LarkMac"
swift Scripts/Icon.swift "$work/LarkMac.iconset"
iconutil -c icns "$work/LarkMac.iconset" -o "$contents/Resources/LarkMac.icns"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"

if [[ -e dist/LarkMac.app ]]; then mv dist/LarkMac.app "$work/previous.app"; fi
mv "$app" dist/
zip="dist/LarkMac-macOS-$arch.zip"
ditto -c -k --sequesterRsrc --keepParent dist/LarkMac.app "$zip"
shasum -a 256 "$zip"
echo "Built $PWD/dist/LarkMac.app"
