#!/usr/bin/env bash
# 一键收集排查信息；会实际执行一次切换，观察光标是否移动
STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
OUT="$STATE_DIR/diagnose.log"
{
  echo "===== $(date '+%F %T') ====="
  echo "--- who / session ---"
  whoami
  echo "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-<empty>}"
  if command -v loginctl >/dev/null 2>&1; then
    loginctl show-session "${XDG_SESSION_ID:-$(id -u)}" -p Type 2>/dev/null || true
  fi
  echo "--- env ---"
  env | grep -E '^(DISPLAY|XAUTHORITY|XDG_RUNTIME_DIR|WAYLAND_DISPLAY|DBUS_SESSION_BUS_ADDRESS)=' | sort
  echo "--- binaries ---"
  for b in xdotool xrandr wmctrl; do
    printf '%s => ' "$b"; command -v "$b" || echo MISSING
  done
  echo "--- xrandr ---"
  xrandr --query 2>&1 || echo "xrandr FAILED"
  echo "--- pointer before ---"
  xdotool getmouselocation --shell 2>&1 || true
  echo "--- windows ---"
  wmctrl -lG 2>&1 || true
  echo "--- run switch next ---"
  /opt/kylin-screen-switch/switch_screen.sh next 2>&1
  echo "exit=$?"
  echo "--- pointer after ---"
  xdotool getmouselocation --shell 2>&1 || true
  echo "--- error.log tail ---"
  tail -40 "$STATE_DIR/error.log" 2>/dev/null || true
} > "$OUT" 2>&1
echo "诊断结果已写入: $OUT"
