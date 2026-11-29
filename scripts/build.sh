#!/bin/sh
set -eu
repo_dir=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
cd "$repo_dir"
app=build/NodeRadar.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun clang -fobjc-arc -fno-omit-frame-pointer -O2 -arch arm64 -arch x86_64 \
  -mmacosx-version-min=13.0 -framework Cocoa -framework WebKit -framework Security \
  Sources/App.m Sources/Ascend.m Sources/Session.m Sources/SSHPassword.m Sources/AskpassChannel.m -o "$app/Contents/MacOS/NodeRadar"
cp Resources/AppIcon.icns Resources/index.html Resources/dashboard.css Resources/dashboard.js \
  Resources/collect.exp Resources/sample.sh "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp Resources/Info.plist "$app/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --strict "$app"
/usr/bin/ditto -c -k --norsrc --keepParent "$app" build/NodeRadar-macOS-universal.zip
echo "Created build/NodeRadar-macOS-universal.zip"
