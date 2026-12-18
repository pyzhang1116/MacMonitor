#!/bin/bash
# 一键备份 + 打标签：源码、构建好的 App、配置与历史数据，打成带版本和时间的 zip
set -euo pipefail
cd "$(dirname "$0")"

VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "MacMonitor.app/Contents/Info.plist" 2>/dev/null || echo "0.0")
STAMP=$(date +%Y%m%d-%H%M)
NAME="MacMonitor-${VER}-${STAMP}"
STAGE="/tmp/bk_$$"
DATA="$HOME/Library/Application Support/MacMonitor"

rm -rf "$STAGE"; mkdir -p "$STAGE/$NAME"
cp -R Sources Tools Resources Package.swift build-app.sh README.md "$STAGE/$NAME/"
[ -d MacMonitor.app ] && cp -R MacMonitor.app "$STAGE/$NAME/"
mkdir -p "$STAGE/$NAME/meta"
defaults export local.macmonitor.app "$STAGE/$NAME/meta/prefs.plist" 2>/dev/null || true
# 数据目录：只备份配置和小文件，history-*.jsonl 每天几十 MB，不塞进备份
if [ -d "$DATA" ]; then
  mkdir -p "$STAGE/$NAME/meta/data"
  rsync -a --exclude 'history-*.jsonl' "$DATA/" "$STAGE/$NAME/meta/data/" 2>/dev/null || true
fi

# git：有仓库就记录一次
if [ -d .git ]; then
  git add -A >/dev/null 2>&1 || true
  git commit -m "backup v$VER $STAMP" >/dev/null 2>&1 || true
  git tag -f "v$VER" >/dev/null 2>&1 || true
  # 逐个远端推：origin=本机裸仓库，github=GitHub（国内网络易断，最多重试 5 次）
  for R in $(git remote); do
    for i in 1 2 3 4 5; do
      git push -q "$R" HEAD >/dev/null 2>&1 && break
      [ "$i" = "5" ] && echo "（推 $R 失败：检查网络/凭证）"
      sleep 3
    done
    git push -q -f "$R" --tags >/dev/null 2>&1 || true   # 同名 tag 要 -f
  done
fi

mkdir -p backups
ditto -c -k --sequesterRsrc --keepParent "$STAGE/$NAME" "backups/$NAME.zip"
rm -rf "$STAGE"

# 只留最近 10 个自动备份
ls -t backups/MacMonitor-*.zip 2>/dev/null | tail -n +11 | xargs -I{} rm -f {}
echo "已备份：backups/$NAME.zip（git: $(git rev-parse --short HEAD 2>/dev/null || echo '无仓库')）"
ls -lh "backups/$NAME.zip"
