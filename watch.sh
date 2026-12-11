#!/usr/bin/env bash
# 自动守护 v3：关副屏后把该屏窗口收回主屏。
#
# v3 的关键改动：不再只依赖「屏幕消失事件」。
#   日志实测发现，很多机器按显示器电源键时 xrandr / sysfs 状态根本不变化
#   （v2 只会打印 baseline 和「开屏」的变多记录，一次都不触发）。
#   因此 v3 增加「主动巡检」这一绝对路径：每隔几秒枚举一次窗口，
#   只要窗口中心落在当前所有【已启用输出】矩形之外，就说明它已经看不见了，
#   直接调用 gather.sh 收回。这与有没有热插拔信号、守护何时启动完全无关。
#
# 另外保留两路辅助：
#   1. 状态「变少」快速路径（xrandr 输出数 / 屏宽 / DRM connected / enabled）
#   2. udev 内核事件监听：事件到达时提高巡检频率，并记录当时 sysfs 摘要，
#      便于事后判断该显示器断电后到底有没有信号。
#
# 环境变量：
#   KSS_BIN_DIR          脚本目录，默认 /opt/kylin-screen-switch
#   KSS_DRM_ROOT         sysfs 根，默认 /sys/class/drm（测试可覆盖）
#   KSS_WATCH_INTERVAL   采集间隔秒，默认 1
#   KSS_SWEEP_EVERY      常态每隔几个 tick 巡检一次窗口，默认 2
#   KSS_ORPHAN_CONFIRM   连续几次发现孤儿窗口才动作，默认 2（防误伤）
#   KSS_GUARD_COOLDOWN   一次回收后冷却几个 tick，默认 5
#   KSS_GUARD_MAX_TICKS  最多循环几次后退出，0=常驻（测试用）
set -u

STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"
LOG="$STATE_DIR/auto-guard.log"
PIDFILE="$STATE_DIR/guard.pid"
UEV_FILE="$STATE_DIR/uevents.log"
DEST="${KSS_BIN_DIR:-/opt/kylin-screen-switch}"
DRM_ROOT="${KSS_DRM_ROOT:-/sys/class/drm}"
INTERVAL="${KSS_WATCH_INTERVAL:-1}"
MAX_TICKS="${KSS_GUARD_MAX_TICKS:-0}"
SWEEP_EVERY="${KSS_SWEEP_EVERY:-2}"
ORPHAN_CONFIRM="${KSS_ORPHAN_CONFIRM:-2}"
COOLDOWN_TICKS="${KSS_GUARD_COOLDOWN:-5}"
CHECK_BIN="$DEST/gather.sh"

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*" >> "$LOG"; }

if [[ -z "${DISPLAY:-}" ]]; then
  for d in :0 :1 :2 :10; do
    if DISPLAY="$d" xrandr --query >/dev/null 2>&1; then export DISPLAY="$d"; break; fi
  done
fi
export DISPLAY="${DISPLAY:-:0}"
if [[ -z "${XAUTHORITY:-}" && -f "$HOME/.Xauthority" ]]; then
  export XAUTHORITY="$HOME/.Xauthority"
fi

# 单实例保护
if [[ -f "$PIDFILE" ]]; then
  oldpid=""
  read -r oldpid < "$PIDFILE" || true
  if [[ "${oldpid:-}" =~ ^[0-9]+$ ]] && [[ "$oldpid" != "$$" ]] && kill -0 "$oldpid" 2>/dev/null; then
    log "已有守护进程 pid=${oldpid}，本实例退出"
    exit 0
  fi
fi
echo $$ > "$PIDFILE"

UEV_PID=""
cleanup() {
  if [[ -n "$UEV_PID" ]] && kill -0 "$UEV_PID" 2>/dev/null; then
    kill "$UEV_PID" 2>/dev/null || true
  fi
  rm -f "$PIDFILE"
}
trap cleanup EXIT
trap 'cleanup; exit 0' TERM INT

# 采集状态：「屏幕宽度 X11启用输出数 DRM已连接数 DRM已启用数」
# xrandr 读不到（会话未就绪/锁屏）时返回 INVALID，主循环跳过本轮，
# 避免把「暂时读不到」误判成「屏幕消失」。
snapshot() {
  local w=0 n=0 dn=0 de=0 line d nm st en
  while IFS= read -r line; do
    case "$line" in
      'SCREEN '*)        w=${line#SCREEN } ;;
      'OUT_ON '*)        n=$(( n + 1 )) ;;
      'DRM_CONNECTED '*) dn=$(( dn + 1 )) ;;
      'DRM_ENABLED '*)   de=$(( de + 1 )) ;;
    esac
  done < <(
    xrandr --query 2>>"$LOG" | awk '
      /^Screen / {
        for (i = 1; i <= NF; i++)
          if ($i == "current") { print "SCREEN", $(i+1); break }
      }
      $2 == "connected" {
        has = 0
        for (i = 1; i <= NF; i++)
          if ($i ~ /^[0-9]+x[0-9]+\+[0-9]+\+[0-9]+$/) { has = 1; break }
        if (has) print "OUT_ON", $1
      }
    '
    for d in "$DRM_ROOT"/card*-*; do
      [[ -d "$d" ]] || continue
      nm=$(basename "$d")
      st=$(cat "$d/status" 2>/dev/null || echo unknown)
      en=$(cat "$d/enabled" 2>/dev/null || echo unknown)
      if [[ "$st" == "connected" ]]; then
        echo "DRM_CONNECTED $nm"
        [[ "$en" == "enabled" ]] && echo "DRM_ENABLED $nm"
      fi
    done
  )
  if (( n < 1 || w < 1 )); then
    printf 'INVALID'
  else
    printf '%s %s %s %s' "$w" "$n" "$dn" "$de"
  fi
}

# 事件发生时记录一份 sysfs 摘要，用来判断硬件到底掉没掉信号
drm_summary() {
  local d nm st en dp out=""
  for d in "$DRM_ROOT"/card*-*; do
    [[ -d "$d" ]] || continue
    nm=$(basename "$d")
    st=$(cat "$d/status" 2>/dev/null || echo "?")
    en=$(cat "$d/enabled" 2>/dev/null || echo "?")
    dp=$(cat "$d/dpms" 2>/dev/null || echo "?")
    out="${out} ${nm}=${st}/${en}/${dp}"
  done
  printf '%s' "${out:- <none>}"
}

run_gather() {
  if [[ -x "$DEST/gather.sh" ]]; then
    "$DEST/gather.sh" >> "$LOG" 2>&1 || log "gather 返回非零，详见 gather.log"
  else
    log "ERROR: 找不到 ${DEST}/gather.sh"
  fi
}

# 内核热插拔事件监听（可选；失败不影响主动巡检）
if command -v udevadm >/dev/null 2>&1; then
  : > "$UEV_FILE"
  if command -v stdbuf >/dev/null 2>&1; then
    stdbuf -oL udevadm monitor --kernel --subsystem-match=drm >> "$UEV_FILE" 2>/dev/null &
  else
    udevadm monitor --kernel --subsystem-match=drm >> "$UEV_FILE" 2>/dev/null &
  fi
  UEV_PID=$!
  sleep 0.2
  if kill -0 "$UEV_PID" 2>/dev/null; then
    log "udev 监听已启动 pid=${UEV_PID}"
  else
    log "udev 监听启动失败（权限不足？），仅使用主动窗口巡检"
    UEV_PID=""
  fi
else
  log "udevadm 不可用，仅使用主动窗口巡检"
fi

log "===== guard v3 started DISPLAY=${DISPLAY} interval=${INTERVAL}s sweep=${SWEEP_EVERY} confirm=${ORPHAN_CONFIRM} drm_root=${DRM_ROOT}"
prev=""
ticks=0
heartbeat=0
invalid_notice=0
orphan_hits=0
cooldown=0
uev_boost=0
last_uev=0

while true; do
  cur="$(snapshot)"

  # ---- A. 内核事件：加快巡检，并留下硬件状态证据 ----
  if [[ -f "$UEV_FILE" ]]; then
    nuev="$(awk 'END { print NR + 0 }' "$UEV_FILE" 2>/dev/null)"
    nuev="${nuev:-0}"
    if [[ "$nuev" =~ ^[0-9]+$ ]] && (( nuev > last_uev )); then
      log "drm uevent 到达 ${last_uev}->${nuev} sysfs:$(drm_summary)"
      last_uev=$nuev
      uev_boost=6
    fi
  fi

  # ---- B. 状态「变少」快速路径 ----
  if [[ "$cur" == "INVALID" ]]; then
    if (( invalid_notice == 0 )); then
      log "xrandr 暂不可用（会话未就绪？），保持等待，不触发"
      invalid_notice=1
    fi
    prev=""
  elif [[ -z "$prev" ]]; then
    log "baseline: ${cur}  (screen_w x11_active drm_connected drm_enabled)"
    prev="$cur"
    invalid_notice=0
  elif [[ "$cur" != "$prev" ]]; then
    pw=0; pn=0; pdn=0; pde=0
    cw=0; cn=0; cdn=0; cde=0
    read -r pw pn pdn pde <<< "$prev"
    read -r cw cn cdn cde <<< "$cur"
    log "state changed: screen_w ${pw}->${cw}, x11_active ${pn}->${cn}, drm_connected ${pdn}->${cdn}, drm_enabled ${pde}->${cde}"

    if (( cn < pn || cw < pw || cdn < pdn || cde < pde )); then
      log "===== 检测到副屏消失信号，触发窗口回收 ====="
      run_gather
      orphan_hits=0
      cooldown=$COOLDOWN_TICKS
      sleep 1
      cur="$(snapshot)"
      [[ "$cur" == "INVALID" ]] && cur="$prev"
      log "post-gather state: ${cur}"
    else
      log "仅为布局增加/属性变化，不触发回收（仍会做窗口可见性巡检）"
    fi
    prev="$cur"
    invalid_notice=0
  fi

  # ---- C. 主动巡检（v3 核心，不依赖任何事件） ----
  (( cooldown > 0 )) && cooldown=$(( cooldown - 1 ))
  do_sweep=0
  if (( cooldown == 0 )) && [[ "$cur" != "INVALID" ]] && [[ -x "$CHECK_BIN" ]]; then
    if (( ticks % SWEEP_EVERY == 0 || uev_boost > 0 )); then do_sweep=1; fi
  fi
  (( uev_boost > 0 )) && uev_boost=$(( uev_boost - 1 ))

  if (( do_sweep )); then
    n="$("$CHECK_BIN" --check 2>>"$LOG")" || n=""
    if [[ "${n:-}" =~ ^[0-9]+$ ]]; then
      if (( n > 0 )); then
        orphan_hits=$(( orphan_hits + 1 ))
        log "orphan windows=${n} confirm=${orphan_hits}/${ORPHAN_CONFIRM} state=${cur}"
        if (( orphan_hits >= ORPHAN_CONFIRM )); then
          log "===== 窗口位于不可见区域，触发窗口回收（主动巡检）====="
          run_gather
          orphan_hits=0
          cooldown=$COOLDOWN_TICKS
          prev="$(snapshot)"
          [[ "$prev" == "INVALID" ]] && prev="$cur"
        fi
      else
        orphan_hits=0
      fi
    fi
  fi

  heartbeat=$(( heartbeat + 1 ))
  if (( heartbeat >= 120 )); then
    log "alive, state=${cur}"
    heartbeat=0
  fi

  ticks=$(( ticks + 1 ))
  if (( MAX_TICKS > 0 && ticks >= MAX_TICKS )); then
    log "达到 MAX_TICKS=${MAX_TICKS}，退出"
    break
  fi
  sleep "$INTERVAL"
done
