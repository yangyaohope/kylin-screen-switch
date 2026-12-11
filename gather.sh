#!/usr/bin/env bash
# 麒麟 V10 SP1 —— 把落在「非主屏」区域的窗口全部收回主屏
#
# 用途：物理关掉副屏电源后，窗口坐标仍留在副屏矩形里（看不见但还活着），
#       此时点击启动器只是激活旧窗口、不会重新定位。本脚本用 wmctrl 把
#       这些窗口显式搬到主屏可见区域，并把光标一起带回来。
#
# 用法：
#   gather.sh              真正执行：所有窗口收回主屏
#   gather.sh --dry-run    只统计、不移动（install.sh 自检用）
#   gather.sh --check      守护专用：只输出「落在所有启用输出矩形之外」的窗口个数，
#                          纯数字到 stdout，不移动任何窗口、不写常规日志
#
# 可选环境变量：
#   KSS_PRIMARY=HDMI-A-0   手动指定主屏输出名（默认取 xrandr 的 primary）
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/gather.log"
DEST="${KSS_BIN_DIR:-/opt/kylin-screen-switch}"

DRY=0
CHECK=0
case "${1:-}" in
  --dry-run) DRY=1 ;;
  --check)   CHECK=1 ;;
esac

if [[ ! -t 2 ]]; then exec 2>>"$LOG"; fi
log()  { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }
die()  { printf 'gather: %s\n' "$*" >&2; log "FATAL: $*"; exit 1; }
# --check 由守护每秒调用，不能把日志刷爆
if (( CHECK )); then
  log() { :; }
else
  log "===== start dry=$DRY DISPLAY=${DISPLAY:-<empty>} SESSION=${XDG_SESSION_TYPE:-<empty>} ====="
fi

for b in xrandr wmctrl xdotool; do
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

# ---- 1. 读取所有「已启用」输出的几何（带 WxH+X+Y 的那一行） ----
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
      # "[x+]" 是字符类；写成 "x+" 会被当成“一个或多个字母 x”
      split(geo, a, "[x+]")
      print $1, a[1], a[2], a[3], a[4], prim
    }
  ' | sort -k4,4n -k5,5n
)
count=${#mons[@]}
(( count >= 1 )) || die "xrandr 读不到任何已启用的显示器，请确认是 X11 会话"

declare -a nameArr wArr hArr xArr yArr
for i in "${!mons[@]}"; do
  read -r mn mw mh mx my mp <<<"${mons[$i]}"
  nameArr[$i]="$mn"; wArr[$i]="$mw"; hArr[$i]="$mh"
  xArr[$i]="$mx";  yArr[$i]="$my"
done
log "monitors=$count: ${mons[*]}"

# ---- 2. 选定主屏：优先 xrandr 标了 primary 的，否则取最左上 ----
pri=-1
for i in "${!mons[@]}"; do
  read -r mn mw mh mx my mp <<<"${mons[$i]}"
  if (( mp == 1 && pri < 0 )); then pri=$i; fi
done
(( pri >= 0 )) || pri=0
if [[ -n "${KSS_PRIMARY:-}" ]]; then
  for i in "${!mons[@]}"; do
    if [[ "${nameArr[$i]}" == "$KSS_PRIMARY" ]]; then pri=$i; break; fi
  done
fi

px=${xArr[$pri]}; py=${yArr[$pri]}
pw=${wArr[$pri]}; ph=${hArr[$pri]}
log "primary=$pri ${nameArr[$pri]} rect=($px,$py,$pw,$ph)"

# ---- 2b. 守护巡检：只回答「有几个窗口落在所有启用输出矩形之外」 ----
# 这是绝对判定，不依赖任何「屏幕消失」事件。只要 xrandr 认为某块区域
# 已经不可见，而窗口坐标还留在那里，就一定能被发现。守护靠它兜底。
if (( CHECK )); then
  orphan=0
  while read -r id desk wx wy ww wh rest; do
    [[ "$id" == 0x* ]] || continue
    [[ "${desk:-}" =~ ^-?[0-9]+$ ]] || continue
    [[ "${wx:-}" =~ ^-?[0-9]+$ && "${wy:-}" =~ ^-?[0-9]+$ ]] || continue
    [[ "${ww:-}" =~ ^-?[0-9]+$ && "${wh:-}" =~ ^-?[0-9]+$ ]] || continue
    (( desk < 0 )) && continue
    (( ww <= 0 || wh <= 0 )) && continue
    # 最小化窗口常被 WM 报成 -32000 之类的哨兵坐标，不能算孤儿
    (( wx < -10000 || wy < -10000 || wx > 10000 || wy > 10000 )) && continue
    # 细长条 = 面板 / 任务栏
    if (( (wh <= 90 && ww >= pw * 8 / 10) || (ww <= 90 && wh >= ph * 8 / 10) )); then continue; fi
    cx=$(( wx + ww / 2 )); cy=$(( wy + wh / 2 ))
    visible=0
    for k in "${!mons[@]}"; do
      if (( cx >= xArr[k] && cx < xArr[k] + wArr[k] && \
            cy >= yArr[k] && cy < yArr[k] + hArr[k] )); then visible=1; break; fi
    done
    (( visible == 0 )) && orphan=$(( orphan + 1 ))
  done < <(wmctrl -lG 2>/dev/null)
  printf '%s\n' "$orphan"
  exit 0
fi

inside_primary() {
  local cx=$1 cy=$2
  (( cx >= px && cx < px + pw && cy >= py && cy < py + ph ))
}

# ---- 2c. 真正移动窗口之前，保存原始布局供 restore.sh 撤销 ----
# --dry-run / --check 绝不写快照（--check 由守护高频调用，不能污染快照）
if (( DRY == 0 && CHECK == 0 )); then
  if [[ -x "$DEST/snapshot.sh" ]]; then
    "$DEST/snapshot.sh" >>"$LOG" 2>&1 || log "snapshot 失败（忽略，不影响本次回收）"
  else
    log "找不到 ${DEST}/snapshot.sh，本次回收无法撤销"
  fi
fi

# ---- 3. 光标也拉回主屏（否则滚轮/按键仍然落在已关闭的屏上） ----
bring_pointer() {
  local tx=$(( px + pw / 2 )) ty=$(( py + ph / 2 ))
  local X=0 Y=0 out=""
  xdotool mousemove "$tx" "$ty" >/dev/null 2>>"$LOG" || true
  sleep 0.05
  out="$(xdotool getmouselocation --shell 2>>"$LOG")" || out=""
  eval "$out"
  if (( X >= px && X < px + pw && Y >= py && Y < py + ph )); then return 0; fi
  xdotool mousemove --screen 0 "$(( pw / 2 ))" "$(( ph / 2 ))" >/dev/null 2>>"$LOG" || true
  log "pointer fallback to --screen 0 (X=$X Y=$Y)"
}

# ---- 4. 枚举窗口，把中心点不在主屏矩形内的搬回来 ----
total=0; moved=0; skipped=0; failed=0; idx=0
while read -r id desk wx wy ww wh rest; do
  [[ "$id" == 0x* ]] || continue
  [[ "${desk:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${wx:-}" =~ ^-?[0-9]+$ && "${wy:-}" =~ ^-?[0-9]+$ ]] || continue
  [[ "${ww:-}" =~ ^-?[0-9]+$ && "${wh:-}" =~ ^-?[0-9]+$ ]] || continue
  total=$(( total + 1 ))

  # 桌面 / 面板 / dock 类窗口不能搬
  if (( desk < 0 )); then
    skipped=$(( skipped + 1 )); log "skip $id sticky desktop=$desk"; continue
  fi
  if (( ww <= 0 || wh <= 0 )); then
    skipped=$(( skipped + 1 )); log "skip $id bad size ${ww}x${wh}"; continue
  fi
  # 细长条 = 顶部/侧边任务栏，避免把面板也拖过来
  if (( (wh <= 90 && ww >= pw * 8 / 10) || (ww <= 90 && wh >= ph * 8 / 10) )); then
    skipped=$(( skipped + 1 )); log "skip $id panel-like ${ww}x${wh}"; continue
  fi

  cx=$(( wx + ww / 2 )); cy=$(( wy + wh / 2 ))
  if inside_primary "$cx" "$cy"; then
    log "keep $id center=($cx,$cy) already on primary"; continue
  fi

  # 原本接近整屏尺寸的，搬回后重新最大化
  is_max=0
  for k in "${!mons[@]}"; do
    if (( ww >= wArr[k] - 8 && ww <= wArr[k] + 8 && \
          wh >= hArr[k] - 8 && wh <= hArr[k] + 8 )); then is_max=1; fi
  done

  nx=$(( px + 40 + (idx % 6) * 28 ))
  ny=$(( py + 40 + (idx % 6) * 28 ))
  nw=$ww; nh=$wh
  maxw=$(( pw - 100 )); maxh=$(( ph - 100 ))
  (( maxw < 300 )) && maxw=$(( pw - 20 ))
  (( maxh < 200 )) && maxh=$(( ph - 20 ))
  (( nw > maxw )) && nw=$maxw
  (( nh > maxh )) && nh=$maxh
  (( nw < 1 )) && nw=1
  (( nh < 1 )) && nh=1

  log "move $id old=($wx,$wy,$ww,$wh) -> new=($nx,$ny,$nw,$nh) max=$is_max"
  idx=$(( idx + 1 ))

  if (( DRY )); then
    moved=$(( moved + 1 ))
    continue
  fi

  wmctrl -i -r "$id" -b remove,maximized_vert,maximized_horz >/dev/null 2>>"$LOG" || true
  wmctrl -i -r "$id" -e "0,$nx,$ny,$nw,$nh" >/dev/null 2>>"$LOG" || true
  sleep 0.05

  # 强制校验落点，没到就换 xdotool 再来一次
  line="$(wmctrl -lG 2>>"$LOG" | awk -v wid="$id" '$1 == wid { print $3, $4, $5, $6; exit }')"
  vx=""; vy=""; vw=""; vh=""
  read -r vx vy vw vh <<<"${line:-}"
  if [[ "${vx:-}" =~ ^-?[0-9]+$ && "${vy:-}" =~ ^-?[0-9]+$ && \
        "${vw:-}" =~ ^-?[0-9]+$ && "${vh:-}" =~ ^-?[0-9]+$ ]]; then
    vcx=$(( vx + vw / 2 )); vcy=$(( vy + vh / 2 ))
    if ! inside_primary "$vcx" "$vcy"; then
      log "verify failed for $id, now=($vx,$vy,$vw,$vh); xdotool fallback"
      xdotool windowmove "$id" "$nx" "$ny" >/dev/null 2>>"$LOG" || true
      xdotool windowsize "$id" "$nw" "$nh" >/dev/null 2>>"$LOG" || true
      sleep 0.05
    fi
  fi

  if (( is_max )); then
    wmctrl -i -r "$id" -b add,maximized_vert,maximized_horz >/dev/null 2>>"$LOG" || true
  fi
  moved=$(( moved + 1 ))
done < <(wmctrl -lG 2>>"$LOG")

if (( DRY == 0 )); then
  bring_pointer
fi

log "done total=$total moved=$moved skipped=$skipped failed=$failed dry=$DRY"

if (( DRY )); then
  printf '自检：主屏 %s (%sx%s，原点 %s,%s)，共 %s 个窗口，其中 %s 个位于主屏之外（本次不移动）。\n' \
    "${nameArr[$pri]}" "$pw" "$ph" "$px" "$py" "$total" "$moved"
else
  printf '窗口回收完成：共检查 %s 个，搬回主屏 %s 个，跳过 %s 个（主屏 %s %sx%s）。\n' \
    "$total" "$moved" "$skipped" "${nameArr[$pri]}" "$pw" "$ph"
fi
exit 0
