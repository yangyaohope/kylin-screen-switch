#!/usr/bin/env bash
# 恢复双屏：把 single.sh 关闭的输出按原几何重新启用。
# 用法: dual.sh （无参数，供 .desktop / 快捷键直接调用）
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/gather.log"
LAYOUT="$STATE_DIR/layout.env"

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
die() { printf 'dual: %s\n' "$*" >&2; log "FATAL: $*"; exit 1; }
log "===== dual start DISPLAY=${DISPLAY:-<empty>} ====="

for b in xrandr xdotool; do
  command -v "$b" >/dev/null || die "缺少 ${b}；请先运行完整离线包的 install.sh"
done
if [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]]; then
  die "当前是 Wayland 会话，X11 工具不可用"
fi
if [[ -z "${DISPLAY:-}" ]]; then
  for d in :0 :1 :2 :10; do
    if DISPLAY="$d" xdotool getdisplaygeometry >/dev/null 2>&1; then export DISPLAY="$d"; break; fi
  done
fi
export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" && -f "$HOME/.Xauthority" ]]; then
  export XAUTHORITY="$HOME/.Xauthority"
fi

count=0
if [[ -s "$LAYOUT" ]]; then
  while read -r out w h x y prim rest; do
    [[ "$out" =~ ^[A-Za-z0-9_-]+$ ]] || continue
    [[ "${w:-}" =~ ^[0-9]+$ && "${h:-}" =~ ^[0-9]+$ ]] || continue
    [[ "${x:-}" =~ ^-?[0-9]+$ && "${y:-}" =~ ^-?[0-9]+$ ]] || continue
    args=(--output "$out" --mode "${w}x${h}" --pos "${x}x${y}")
    if [[ "${prim:-0}" == "1" ]]; then args+=(--primary); fi
    if xrandr "${args[@]}" >>"$LOG" 2>&1; then
      log "restore $out ${w}x${h}+${x}+${y} primary=${prim:-0} OK"
      count=$(( count + 1 ))
    else
      log "restore $out with explicit geometry FAILED, will fall back to --auto"
    fi
  done < "$LAYOUT"
fi

# 检查实际启用了几个输出，不够就用 xrandr --auto 兜底
active_now=$(xrandr --query 2>>"$LOG" | awk '
  $2 == "connected" {
    for (i = 1; i <= NF; i++)
      if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { n++; break }
  }
  END { print n + 0 }
')
log "active outputs after restore = $active_now (explicit=$count)"

if (( active_now < 2 )); then
  log "fallback: xrandr --auto"
  xrandr --auto >>"$LOG" 2>&1 || true
  active_now=$(xrandr --query 2>>"$LOG" | awk '
    $2 == "connected" {
      for (i = 1; i <= NF; i++)
        if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { n++; break }
    }
    END { print n + 0 }
  ')
fi

if (( active_now >= 2 )); then
  echo "双屏已恢复（$active_now 个输出已启用）。窗口仍在主屏，需要的话可手动拖回副屏。"
else
  echo "未能恢复双屏，请检查副屏是否重新接通电源/信号线，或在系统「显示设置」里手动启用。"
fi
log "done active=$active_now"
exit 0
