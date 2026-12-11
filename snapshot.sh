#!/usr/bin/env bash
# 保存「窗口被收回主屏之前」的原始布局，供 restore.sh 撤销。
#
# 只在【当前是双屏/多屏】且【确实有窗口位于主屏之外】时才写快照。
# 这样重复按「关闭副屏」、或守护在单屏状态下触发回收，都不会用
# 「窗口已全挤在主屏」的错误状态覆盖掉真正可撤销的快照。
#
# 快照格式（每行一个窗口）：
#   <winid> <desktop> <x> <y> <w> <h> <was_maximized>
# 首行 # 开头的是元信息。
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/gather.log"
SNAP="$STATE_DIR/window-layout.snapshot"

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

for b in xrandr wmctrl; do
  command -v "$b" >/dev/null || { log "snapshot: 缺少 ${b}，跳过"; exit 0; }
done
if [[ -z "${DISPLAY:-}" ]]; then
  for d in :0 :1 :2 :10; do
    if DISPLAY="$d" xrandr --query >/dev/null 2>&1; then export DISPLAY="$d"; break; fi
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
      # "[x+]" 是字符类；写成 "x+" 会被当成「一个或多个字母 x」
      split(geo, a, "[x+]")
      print $1, a[1], a[2], a[3], a[4], prim
    }
  ' | sort -k4,4n -k5,5n
)
active=${#mons[@]}
if (( active < 2 )); then
  log "snapshot: 当前仅 ${active} 个启用输出，保留已有快照（不覆盖）"
  exit 0
fi

declare -a nameArr wArr hArr xArr yArr
pri=-1
for i in "${!mons[@]}"; do
  read -r mn mw mh mx my mp <<<"${mons[$i]}"
  nameArr[$i]="$mn"; wArr[$i]="$mw"; hArr[$i]="$mh"
  xArr[$i]="$mx";  yArr[$i]="$my"
  if (( mp == 1 && pri < 0 )); then pri=$i; fi
done
(( pri >= 0 )) || pri=0
px=${xArr[$pri]}; py=${yArr[$pri]}
pw=${wArr[$pri]}; ph=${hArr[$pri]}

tmp="$SNAP.tmp.$$"
printf '# saved=%s outputs=%s primary=%s\n' \
  "$(date '+%F %T')" "$active" "${nameArr[$pri]}" > "$tmp"

saved=0
off_primary=0
while read -r id desk wx wy ww wh rest; do
  [[ "$id" == 0x* ]] || continue
  [[ "${desk:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${wx:-}" =~ ^-?[0-9]+$ && "${wy:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${ww:-}" =~ ^-?[0-9]+$ && "${wh:-}" =~ ^-?[0-9]+$ ]] || continue
  (( desk < 0 )) && continue
  (( ww <= 0 || wh <= 0 )) && continue
  # 最小化窗口的哨兵坐标、以及面板/dock 不记入快照（回收时本来也不动它们）
  (( wx < -10000 || wy < -10000 || wx > 10000 || wy > 10000 )) && continue
  if (( (wh <= 90 && ww >= pw * 8 / 10) || (ww <= 90 && wh >= ph * 8 / 10) )); then continue; fi

  cx=$(( wx + ww / 2 )); cy=$(( wy + wh / 2 ))
  if (( cx < px || cx >= px + pw || cy < py || cy >= py + ph )); then
    off_primary=$(( off_primary + 1 ))
  fi

  is_max=0
  for k in "${!mons[@]}"; do
    if (( ww >= wArr[k] - 8 && ww <= wArr[k] + 8 && \
          wh >= hArr[k] - 8 && wh <= hArr[k] + 8 )); then is_max=1; fi
  done
  printf '%s %s %s %s %s %s %s\n' "$id" "$desk" "$wx" "$wy" "$ww" "$wh" "$is_max" >> "$tmp"
  saved=$(( saved + 1 ))
done < <(wmctrl -lG 2>>"$LOG")

if (( off_primary == 0 )); then
  rm -f "$tmp"
  log "snapshot: 所有窗口都在主屏，保留已有快照（不覆盖）"
  exit 0
fi

mv "$tmp" "$SNAP"
log "snapshot: 已保存 ${saved} 个窗口（${off_primary} 个位于主屏之外）-> ${SNAP}"
printf '已保存 %s 个窗口的原始位置。\n' "$saved"
exit 0
