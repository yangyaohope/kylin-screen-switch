#!/usr/bin/env bash
# 撤销「窗口收回主屏」：
#   1) 若副屏输出还没启用，先调用 dual.sh 恢复双屏（否则窗口搬回副屏坐标会立刻不可见）；
#   2) 按 window-layout.snapshot 把每个窗口放回原来的屏幕、坐标和尺寸；
#   3) 原本最大化的窗口重新最大化；已经关闭的窗口自动跳过。
#
# 用法: restore.sh （无参数，供 .desktop / 快捷键 / 桌面图标直接调用）
# 快照保留，允许重复撤销；下一次执行「关闭副屏」时会写入新快照覆盖。
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/gather.log"
SNAP="$STATE_DIR/window-layout.snapshot"
DEST="${KSS_BIN_DIR:-/opt/kylin-screen-switch}"

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
die() { printf 'restore: %s\n' "$*" >&2; log "FATAL: $*"; exit 1; }
log "===== restore start DISPLAY=${DISPLAY:-<empty>} ====="

for b in xrandr wmctrl xdotool; do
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

count_active() {
  xrandr --query 2>>"$LOG" | awk '
    $2 == "connected" {
      for (i = 1; i <= NF; i++)
        if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { n++; break }
    }
    END { print n + 0 }
  '
}

active=$(count_active)
if (( active < 2 )); then
  log "当前仅 ${active} 个启用输出，先恢复双屏"
  if [[ -x "$DEST/dual.sh" ]]; then
    "$DEST/dual.sh" >>"$LOG" 2>&1 || log "dual.sh 返回非零，继续尝试还原窗口"
    sleep 0.4
  else
    log "warning: 找不到 ${DEST}/dual.sh，跳过输出恢复"
  fi
  active=$(count_active)
  log "输出恢复后 active=${active}"
else
  log "双屏已启用（active=${active}），跳过 dual.sh"
fi

if [[ ! -s "$SNAP" ]]; then
  echo "没有可撤销的窗口快照：已确保双屏恢复，但没有窗口位置记录。"
  echo "（快照只在你执行过「关闭副屏 / 窗口收回主屏」之后生成。）"
  log "no snapshot: only outputs restored"
  exit 0
fi

restored=0
skipped=0
failed=0
while read -r id desk sx sy sw sh max rest; do
  [[ "${id:-}" == 0x* ]] || continue
  [[ "${desk:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${sx:-}" =~ ^-?[0-9]+$ && "${sy:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${sw:-}" =~ ^-?[0-9]+$ && "${sh:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${max:-0}" =~ ^[01]$ ]] || max=0
  (( sw <= 0 || sh <= 0 )) && { skipped=$(( skipped + 1 )); continue; }

  # 窗口可能已经被关掉；只还原仍然存在的
  exists="$(wmctrl -lG 2>>"$LOG" | awk -v wid="$id" '$1 == wid { print $3, $4, $5, $6; exit }')"
  if [[ -z "$exists" ]]; then
    log "skip ${id}: 窗口已不存在"
    skipped=$(( skipped + 1 ))
    continue
  fi

  wmctrl -i -r "$id" -b remove,maximized_vert,maximized_horz >/dev/null 2>>"$LOG" || true
  wmctrl -i -r "$id" -e "0,${sx},${sy},${sw},${sh}" >/dev/null 2>>"$LOG" || true
  sleep 0.05

  # 强制校验落点，没到就用 xdotool 再试一次
  line="$(wmctrl -lG 2>>"$LOG" | awk -v wid="$id" '$1 == wid { print $3, $4, $5, $6; exit }')"
  vx=""; vy=""; vw=""; vh=""
  read -r vx vy vw vh <<<"${line:-}"
  if [[ "${vx:-}" =~ ^-?[0-9]+$ && "${vy:-}" =~ ^-?[0-9]+$ ]]; then
    if (( vx != sx || vy != sy )); then
      log "verify failed for ${id}, now=(${vx},${vy}); xdotool fallback"
      xdotool windowmove "$id" "$sx" "$sy" >/dev/null 2>>"$LOG" || true
      xdotool windowsize "$id" "$sw" "$sh" >/dev/null 2>>"$LOG" || true
      sleep 0.05
    fi
  else
    failed=$(( failed + 1 ))
  fi

  if (( max == 1 )); then
    wmctrl -i -r "$id" -b add,maximized_vert,maximized_horz >/dev/null 2>>"$LOG" || true
  fi
  log "restore ${id} -> (${sx},${sy},${sw},${sh}) max=${max}"
  restored=$(( restored + 1 ))
done < "$SNAP"

log "restore done restored=${restored} skipped=${skipped} failed=${failed} active=${active}"
if (( restored == 0 )); then
  echo "未还原任何窗口（快照里的窗口可能都已关闭）。双屏状态：${active} 个输出已启用。"
else
  echo "撤销完成：已把 ${restored} 个窗口放回原屏幕和原位置（跳过 ${skipped} 个已关闭窗口）。"
fi
exit 0
