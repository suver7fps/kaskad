#!/bin/sh
# Собирает Kaskad.app из kaskad_mac.s (нужны инструменты разработчика Apple).
set -e
cd "$(dirname "$0")"
APP=Kaskad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
clang -o "$APP/Contents/MacOS/kaskad" kaskad_mac.s \
      -framework Cocoa -lobjc -Wl,-no_data_const -mmacosx-version-min=12.0
strip "$APP/Contents/MacOS/kaskad"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>      <string>kaskad</string>
  <key>CFBundleIdentifier</key>      <string>local.kaskad.game</string>
  <key>CFBundleName</key>            <string>Каскад</string>
  <key>CFBundleDisplayName</key>     <string>Каскад</string>
  <key>CFBundlePackageType</key>     <string>APPL</string>
  <key>CFBundleShortVersionString</key> <string>1.0</string>
  <key>CFBundleVersion</key>         <string>1</string>
  <key>LSMinimumSystemVersion</key>  <string>12.0</string>
  <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"
echo "Готово: $(pwd)/$APP"
du -sh "$APP"
