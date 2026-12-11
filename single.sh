#!/usr/bin/env bash
# 「软件关屏」：先把副屏上的窗口收回主屏，再让 X11 真正禁用副屏输出。
# 用它代替按显示器的物理电源键 —— 这样 X server 知道屏幕没了，
# 窗口、光标、焦点都会留在还亮着的那块屏上。
#
# 用法: single.sh （无参数，供 .desktop / 快捷键直接调用）
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/gather.log"
LAYOUT="$STATE_DIR/layout.env"
DEST="${KSS_BIN_DIR:-/opt/kylin-screen-switch}"

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
die() { printf 'single: %s\n' "$*" >&2; log "FATAL: $*"; exit 1; }
log "===== single start DISPLAY=${DISPLAY:-<empty>} ====="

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

declare -a mons=()
while IFS= read -r mline; do
  [[ -n "$mline" ]] && mons+=("$mline")
done < <(
  xrandr --query 2>>"$LOG" | awk '
    $2 == "connected" {
      geo = ""; prim = 0
      for (i = 1; i <= NF; i++) {
        if ($i == "primary") prim = 1
        if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { geo = $i; break }
      }
      if (geo == "") next
      split(geo, a, "[x+]")
      print $1, a[1], a[2], a[3], a[4], prim
    }
  ' | sort -k4,4n -k5,5n
)
active=${#mons[@]}
(( active >= 1 )) || die "xrandr 读不到任何已启用的显示器"

declare -a nameArr wArr hArr xArr yArr
pri=-1
for i in "${!mons[@]}"; do
  read -r mn mw mh mx my mp <<<"${mons[$i]}"
  nameArr[$i]="$mn"; wArr[$i]="$mw"; hArr[$i]="$mh"
  xArr[$i]="$mx";  yArr[$i]="$my"
  if (( mp == 1 && pri < 0 )); then pri=$i; fi
done
(( pri >= 0 )) || pri=0
log "active=$active primary=$pri ${nameArr[$pri]}"

# 记录完整布局，供 dual.sh 还原；只在确实是双屏时覆盖，避免重复按丢失信息
if (( active >= 2 )); then
  : > "$LAYOUT"
  for i in "${!mons[@]}"; do
    printf '%s %s %s %s %s %s\n' "${nameArr[$i]}" "${wArr[$i]}" "${hArr[$i]}" \
      "${xArr[$i]}" "${yArr[$i]}" "$([[ $i -eq $pri ]] && echo 1 || echo 0)" >> "$LAYOUT"
  done
  log "saved layout ($active outputs) to $LAYOUT"
elif [[ ! -f "$LAYOUT" ]]; then
  log "warning: 当前已是单屏且没有历史布局记录，恢复时将使用 xrandr --auto"
fi

# 1) 先把窗口全部搬回主屏（含光标）
if [[ -x "$DEST/gather.sh" ]]; then
  "$DEST/gather.sh" >>"$LOG" 2>&1 || log "gather returned non-zero"
else
  log "warning: 找不到 $DEST/gather.sh，跳过窗口收拢"
fi

if (( active < 2 )); then
  echo "当前只有一个已启用输出，无需关闭；已把游离窗口收回主屏。"
  log "already single screen, done"
  exit 0
fi

# 2) 再禁用其余输出，让 X server 真正缩小屏幕
off_list=""
for i in "${!mons[@]}"; do
  (( i == pri )) && continue
  out="${nameArr[$i]}"
  if xrandr --output "$out" --off >>"$LOG" 2>&1; then
    off_list="$off_list $out"
    log "xrandr --output $out --off OK"
  else
    log "xrandr --output $out --off FAILED"
  fi
done

# 3) 屏幕尺寸变了，光标可能被 clamp，再拉回主屏中心一次
xdotool mousemove "$(( xArr[pri] + wArr[pri] / 2 ))" \
                  "$(( yArr[pri] + hArr[pri] / 2 ))" >/dev/null 2>>"$LOG" || true

log "done, disabled:${off_list:-<none>}"
echo "已关闭副屏输出:${off_list:-<none>}，窗口和光标已全部留在 ${nameArr[$pri]}。"
echo "需要恢复双屏时按 Ctrl+Alt+Up（或运行 /opt/kylin-screen-switch/dual.sh）。"
exit 0
