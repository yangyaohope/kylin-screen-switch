#!/usr/bin/env bash
# 临时探针：绑定到一个测试快捷键，用来确认“快捷键是否真的触发了”
STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
{
  echo "===== $(date '+%F %T') ====="
  echo "DISPLAY=${DISPLAY:-<empty}> XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-<empty>} USER=${USER:-<empty>}"
} >> "$STATE_DIR/shortcut-probe.log"
