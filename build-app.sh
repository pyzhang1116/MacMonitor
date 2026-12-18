#!/bin/bash
# 打包 MacMonitor.app（无 Xcode，仅 Command Line Tools）
set -euo pipefail
cd "$(dirname "$0")"

APP="MacMonitor.app"

echo "==> release 编译"
swift build -c release

echo "==> 组装 App 包"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/MacMonitor "$APP/Contents/MacOS/MacMonitor"
chmod +x "$APP/Contents/MacOS/MacMonitor"

cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/macmonitor-smart "$APP/Contents/Resources/"
cp Resources/macmonitor-smartinfo "$APP/Contents/Resources/"
cp Resources/install-power.sh "$APP/Contents/Resources/"
cp Resources/uninstall-power.sh "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/macmonitor-smart" \
         "$APP/Contents/Resources/macmonitor-smartinfo" \
         "$APP/Contents/Resources/install-power.sh" \
         "$APP/Contents/Resources/uninstall-power.sh"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MacMonitor</string>
  <key>CFBundleDisplayName</key><string>Mac 状态监控</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>local.macmonitor.app</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleShortVersionString</key><string>4.4</string>
  <key>CFBundleExecutable</key><string>MacMonitor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSBluetoothAlwaysUsageDescription</key>
  <string>读取蓝牙键盘/鼠标的名称与电量，只在本机显示，不上传。</string>
</dict>
</plist>
PLIST

echo "==> ad-hoc 签名"
# 固定签名身份：这样每次重建后「辅助功能」授权不会失效（adhoc 会每次都变）
IDENTITY="MacMonitor Dev"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
  codesign --force --deep --sign "$IDENTITY" "$APP" 2>/dev/null || codesign --force --sign "$IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP" 2>/dev/null || codesign --force --sign - "$APP"
fi

echo "==> 完成：$(pwd)/$APP"
du -sh "$APP"
