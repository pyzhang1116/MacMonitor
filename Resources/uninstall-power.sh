#!/bin/bash
# 卸载功耗采样守护进程（由 App 通过 osascript 以管理员权限调用）
set -euo pipefail

PLIST=/Library/LaunchDaemons/local.macmonitor.powermetrics.plist
HELPER=/usr/local/libexec/macmonitor-power.sh
LOG=/tmp/macmonitor_power.log
LABEL=local.macmonitor.powermetrics

/bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
/bin/launchctl unload "$PLIST" 2>/dev/null || true
/bin/rm -f "$PLIST"
/bin/rm -f "$HELPER"
/bin/rm -f "$LOG" "$LOG.tmp"
echo "uninstalled"

# 硬盘健康守护
/bin/launchctl bootout system/local.macmonitor.smart 2>/dev/null || true
/bin/rm -f /Library/LaunchDaemons/local.macmonitor.smart.plist \
         /usr/local/libexec/macmonitor-smart.sh \
         /usr/local/libexec/macmonitor-smartinfo \
         /tmp/macmonitor_smart.txt
