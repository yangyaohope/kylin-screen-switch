#!/usr/bin/env bash
# 麒麟 V10 SP1 双屏“光标 + 焦点”切换 —— 修复版核心脚本
# 用法: switch_screen.sh next|prev|left|right|1|2
#
# 修复点（相对第一版）：
#  1. mousemove 之后强制校验光标是否真的到达目标点；没到就换方式重试。
#  2. 三种移动方式：Xinerama --screen 相对坐标 / 绝对坐标 / 分步相对移动。
#  3. 窗口激活按“目标屏幕矩形”选窗口，不再误激活原屏窗口。
#  4. 所有错误落地到 error.log，快捷键环境静默失败也能查。
#  5. 自动补齐 DISPLAY / XAUTHORITY，明确拒绝 Wayland 会话。

set -u

cmd="${1:-next}"
STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/error.log"

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
log "===== start cmd=$cmd DISPLAY=${DISPLAY:-<empty>} SESSION=${XDG_SESSION_TYPE:-<empty>} ====="

die() { printf 'screen-switch: %s\n' "$*" >&2; log "FATAL: $*"; exit 1; }

for b in xdotool xrandr wmctrl; do
  command -v "$b" >/dev/null || die "缺少 ${b}；请先运行完整离线包的 install.sh"
done

if [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]]; then
  die "当前是 Wayland 会话，X11 工具不可用；请在登录界面选择 X11 / UKUI on Xorg 后重登"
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
log "env DISPLAY=$DISPLAY XAUTHORITY=${XAUTHORITY:-<empty>}"

# ---- 1. 读取显示器布局，按左->右、上->下排序 ----
declare -a monitors=()
while IFS= read -r mline; do
  [[ -n "$mline" ]] && monitors+=("$mline")
done < <(
  xrandr --query 2>>"$LOG" | awk '
    / connected/ {
      geo = ""
      for (i = 1; i <= NF; i++) {
        if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { geo = $i; break }
      }
      if (geo == "") next
      # "[x+]" 是字符类，匹配 x 或 +；不能写 "x+"（会被当成“一个或多个 x”）
      split(geo, a, "[x+]")
      print $1, a[1], a[2], a[3], a[4]
    }
  ' | sort -k4,4n -k5,5n
)
count=${#monitors[@]}
log "xrandr monitors=$count: ${monitors[*]:-<none>}"
if (( count < 2 )); then
  xrandr --query >> "$LOG" 2>&1 || true
  die "只检测到 $count 个显示器；请确认是 X11 会话并把 error.log 发我"
fi

declare -a nArr wArr hArr xArr yArr cxArr cyArr
for i in "${!monitors[@]}"; do
  read -r n w h x y <<<"${monitors[$i]}"
  nArr[$i]="$n"; wArr[$i]="$w"; hArr[$i]="$h"; xArr[$i]="$x"; yArr[$i]="$y"
  cxArr[$i]=$(( x + w / 2 )); cyArr[$i]=$(( y + h / 2 ))
done

# ---- 2. 当前光标位置 ----
eval "$(xdotool getmouselocation --shell)" || die "无法读取鼠标位置"
px=${X:-0}; py=${Y:-0}
log "pointer before X=$px Y=$py SCREEN=${SCREEN:-?} WINDOW=${WINDOW:-?}"

cur=-1
for i in "${!monitors[@]}"; do
  if (( px >= xArr[i] && px < xArr[i]+wArr[i] && py >= yArr[i] && py < yArr[i]+hArr[i] )); then
    cur=$i; break
  fi
done
if (( cur < 0 )); then
  best=0; bestd=999999999
  for i in "${!monitors[@]}"; do
    d=$(( (px-cxArr[i])*(px-cxArr[i]) + (py-cyArr[i])*(py-cyArr[i]) ))
    if (( d < bestd )); then bestd=$d; best=$i; fi
  done
  cur=$best
fi
printf '%s %s\n' "$px" "$py" > "$STATE_DIR/pos.$cur"

# ---- 3. 目标屏幕 ----
target=-1
case "$cmd" in
  next)  target=$(( (cur + 1) % count )) ;;
  prev)  target=$(( (cur - 1 + count) % count )) ;;
  left)
    for i in "${!monitors[@]}"; do
      if (( cxArr[i] < cxArr[cur] )); then
        if (( target < 0 || cxArr[i] > cxArr[target] )); then target=$i; fi
      fi
    done
    (( target >= 0 )) || target=$cur
    ;;
  right)
    for i in "${!monitors[@]}"; do
      if (( cxArr[i] > cxArr[cur] )); then
        if (( target < 0 || cxArr[i] < cxArr[target] )); then target=$i; fi
      fi
    done
    (( target >= 0 )) || target=$cur
    ;;
  *)
    if [[ "$cmd" =~ ^[0-9]+$ ]] && (( cmd >= 1 && cmd <= count )); then
      target=$(( cmd - 1 ))
    else
      die "未知参数: $cmd"
    fi
    ;;
esac

# ---- 4. 落点：优先恢复该屏上次位置 ----
tx=${cxArr[$target]}; ty=${cyArr[$target]}
if [[ -f "$STATE_DIR/pos.$target" ]]; then
  read -r sx sy < "$STATE_DIR/pos.$target" || true
  if [[ "${sx:-}" =~ ^-?[0-9]+$ && "${sy:-}" =~ ^-?[0-9]+$ ]] && \
     (( sx >= xArr[target] && sx < xArr[target]+wArr[target] && \
        sy >= yArr[target] && sy < yArr[target]+hArr[target] )); then
    tx=$sx; ty=$sy
  fi
fi
log "target screen=$target (${nArr[$target]}) rect=(${xArr[$target]},${yArr[$target]},${wArr[$target]},${hArr[$target]}) landing=($tx,$ty)"

# ---- 5. 移动光标：三种方式，每种都校验 ----
near() {
  local d
  d=$(( $1 - $2 ))
  (( d < 0 )) && d=$(( -d ))
  (( d <= 14 ))
}

pointer_ok() {
  local out X2=0 Y2=0 S2=0
  out="$(xdotool getmouselocation --shell 2>>"$LOG")" || return 1
  eval "$out"
  X2=${X:-0}; Y2=${Y:-0}; S2=${SCREEN:-0}
  # 绝对坐标命中
  if near "$X2" "$tx" && near "$Y2" "$ty"; then return 0; fi
  # Xinerama 相对坐标命中（getmouselocation 可能返回相对坐标）
  local rx=$(( tx - xArr[target] )) ry=$(( ty - yArr[target] ))
  if near "$X2" "$rx" && near "$Y2" "$ry"; then return 0; fi
  return 1
}

method=""
# 方式 A：Xinerama 屏幕相对坐标（绕过 root 坐标被 clamp 的问题）
for s in "${!monitors[@]}"; do
  sx=$(( tx - xArr[s] )); sy=$(( ty - yArr[s] ))
  (( sx < 0 || sy < 0 )) && continue
  xdotool mousemove --screen "$s" "$sx" "$sy" >/dev/null 2>>"$LOG"
  sleep 0.07
  if pointer_ok; then method="screen:$s"; break; fi
done
log "after method A: method=${method:-none}"

# 方式 B：绝对坐标，重试数次
if [[ -z "$method" ]]; then
  for n in 1 2 3; do
    xdotool mousemove --sync "$tx" "$ty" >/dev/null 2>>"$LOG"
    sleep 0.07
    if pointer_ok; then method="absolute"; break; fi
  done
fi
log "after method B: method=${method:-none}"

# 方式 C：分步相对移动，模拟真实鼠标穿过跨屏边界
if [[ -z "$method" ]]; then
  eval "$(xdotool getmouselocation --shell 2>>"$LOG")" || true
  cx=${X:-0}; cy=${Y:-0}
  dx=$(( tx - cx )); dy=$(( ty - cy ))
  steps=16
  for i in $(seq 1 "$steps"); do
    mx=$(( (dx*i)/steps - (dx*(i-1))/steps ))
    my=$(( (dy*i)/steps - (dy*(i-1))/steps ))
    xdotool mousemove_relative -- "$mx" "$my" >/dev/null 2>>"$LOG"
    sleep 0.02
  done
  sleep 0.12
  if pointer_ok; then method="relative-steps"; fi
fi
log "after method C: method=${method:-none}"

# ---- 6. 激活目标屏窗口（按矩形筛选，绝不误激活原屏窗口） ----
winid=""
while read -r id desk wx wy ww wh rest; do
  [[ "$id" == 0x* ]] || continue
  wcx=$(( wx + ww / 2 )); wcy=$(( wy + wh / 2 ))
  if (( wcx >= xArr[target] && wcx < xArr[target]+wArr[target] && \
        wcy >= yArr[target] && wcy < yArr[target]+hArr[target] )); then
    winid=$id
  fi
done < <(wmctrl -lG 2>>"$LOG")

# 兜底：用 xdotool 遍历可见窗口几何
if [[ -z "$winid" ]]; then
  for id in $(xdotool search --onlyvisible --name . 2>>"$LOG"); do
    eval "$(xdotool getwindowgeometry --shell "$id" 2>>"$LOG")" || continue
    gx=${X:-0}; gy=${Y:-0}; gw=${WIDTH:-0}; gh=${HEIGHT:-0}
    wcx=$(( gx + gw / 2 )); wcy=$(( gy + gh / 2 ))
    if (( gw > 0 && wcx >= xArr[target] && wcx < xArr[target]+wArr[target] && \
          wcy >= yArr[target] && wcy < yArr[target]+hArr[target] )); then
      winid=$id
    fi
  done
fi

if [[ -n "$winid" ]]; then
  wmctrl -i -a "$winid" >/dev/null 2>>"$LOG" || \
    xdotool windowactivate --sync "$winid" >/dev/null 2>>"$LOG" || true
  xdotool windowfocus "$winid" >/dev/null 2>>"$LOG" || true
fi

# ---- 7. 结果 ----
printf 'screen-switch: %s -> %s (%s), cursor=(%s,%s)\n' \
  "${nArr[$cur]}" "${nArr[$target]}" "$cmd" "$tx" "$ty" >> "$STATE_DIR/last-switch.log"
log "done method=${method:-FAILED} pointer_moved=$([[ -n "$method" ]] && echo yes || echo no) winid=${winid:-<none>}"

if [[ -z "$method" ]]; then
  printf 'screen-switch: 光标未能移动到目标屏，详见 %s\n' "$LOG" >&2
  exit 2
fi
exit 0
