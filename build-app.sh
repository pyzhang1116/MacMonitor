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
  <key>CFBundleIdentifier</key><string>com.pyzhang.macmonitor</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>CFBundleShortVersionString</key><string>4.9</string>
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

echo "==> 签名"
# 注意：不要用 --deep。--deep 会把主 bundle 签成 ad-hoc（实测 Authority 变空），
# 而 TCC（辅助功能/蓝牙）认的是 identifier + 证书 leaf，签名一变授权就失效。
IDENTITY="MacMonitor Dev"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$IDENTITY"; then
  for i in 1 2 3 4; do
    codesign --force --sign "$IDENTITY" "$APP" && break
    echo "签名重试 $i"; sleep 1
  done
  sleep 1
  codesign -dvv "$APP" 2>&1 | grep -q "Authority=" || { echo "签名失败：没有证书链"; exit 1; }
else
  echo "!! 找不到证书 MacMonitor Dev，退回 ad-hoc（辅助功能授权会失效）"
  codesign --force --sign - "$APP"
fi
codesign -dvv "$APP" 2>&1 | grep -E "Authority|Identifier" || true

echo "==> 完成：$(pwd)/$APP"
du -sh "$APP"
