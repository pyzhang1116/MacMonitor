#!/bin/bash
# 安装功耗采样守护进程（由 App 通过 osascript 以管理员权限调用）
set -euo pipefail

HELPER=/usr/local/libexec/macmonitor-power.sh
PLIST=/Library/LaunchDaemons/local.macmonitor.powermetrics.plist
LABEL=local.macmonitor.powermetrics
LOG=/tmp/macmonitor_power.log

mkdir -p /usr/local/libexec

cat > "$HELPER" <<'EOS'
#!/bin/bash
# MacMonitor 功耗采样器：仅读取 powermetrics 的功耗行，写入 /tmp 供 App 读取
LOG=/tmp/macmonitor_power.log
touch "$LOG"
chmod 644 "$LOG"
while true; do
  TS=$(/bin/date +%s)
  OUT=$(/usr/bin/powermetrics -s cpu_power,gpu_power -i 400 -n 1 -b 1 2>/dev/null | /usr/bin/grep -E "Power:|Fan:|active frequency:|active residency:")
  if [ -n "$OUT" ]; then
    echo "$TS $OUT" >> "$LOG"
    SIZE=$(/usr/bin/stat -f%z "$LOG" 2>/dev/null || echo 0)
    if [ "$SIZE" -gt 100000 ]; then
      /usr/bin/tail -n 60 "$LOG" > "$LOG.tmp" && /bin/mv "$LOG.tmp" "$LOG"
      /bin/chmod 644 "$LOG"
    fi
  fi
  /bin/sleep 1
done
EOS

chmod 755 "$HELPER"
chown root:wheel "$HELPER"

cat > "$PLIST" <<'EOP'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>local.macmonitor.powermetrics</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>/usr/local/libexec/macmonitor-power.sh</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>/dev/null</string>
    <key>StandardErrorPath</key>
    <string>/dev/null</string>
</dict>
</plist>
EOP

chmod 644 "$PLIST"
chown root:wheel "$PLIST"

/bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
/bin/launchctl bootstrap system "$PLIST" 2>/dev/null || /bin/launchctl load -w "$PLIST"

sleep 3
if [ -s "$LOG" ]; then
  echo "installed ok"
else
  echo "installed, waiting for first sample"
fi

# ---------------------------------------------------------------
# v2.9：SMART 改由 App 内置工具直读（普通用户权限即可，不需要 root）
# 这里只保留工具副本，并清掉 v2.8 装过的 root 采集守护，避免它每 5 分钟写无效快照
# ---------------------------------------------------------------
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -x "$SELF_DIR/macmonitor-smartinfo" ]; then
  /bin/cp "$SELF_DIR/macmonitor-smartinfo" /usr/local/libexec/macmonitor-smartinfo
  /bin/chmod 755 /usr/local/libexec/macmonitor-smartinfo
  /usr/sbin/chown root:wheel /usr/local/libexec/macmonitor-smartinfo
fi

/bin/launchctl bootout system/local.macmonitor.smart 2>/dev/null || true
/bin/rm -f /Library/LaunchDaemons/local.macmonitor.smart.plist \
            /usr/local/libexec/macmonitor-smart.sh \
            /tmp/macmonitor_smart.txt

echo "smart daemon removed"
