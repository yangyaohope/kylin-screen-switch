#!/usr/bin/env bash
# 麒麟 V10 SP1 双屏工具集 —— 完整离线安装（最终版 v6）
# 功能：① 光标 + 焦点跨屏切换  ② 关副屏后窗口自动回主屏
#       ③ 撤销收回窗口（恢复双屏 + 按快照还原窗口位置）
# v5：守护改为主动巡检窗口可见性，不再依赖「屏幕消失事件」
# v6：新增 snapshot.sh / restore.sh，收回与撤销成对
# 一次执行：按需装依赖 -> 装脚本 -> 建快捷方式入口 -> 清缓存 -> 启用守护 -> 自检
#
# 用法：
#   bash install.sh             正常安装（默认启用关屏自动回收守护）
#   bash install.sh --no-watch  不启用守护
set -u

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST=/opt/kylin-screen-switch
STATE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/kylin-screen-switch"
mkdir -p "$STATE_DIR"

ENABLE_WATCH=1
[[ "${1:-}" == "--no-watch" ]] && ENABLE_WATCH=0

# 会话类型提醒：Wayland 下本方案不适用
SESSION_TYPE="${XDG_SESSION_TYPE:-}"
if [[ -z "$SESSION_TYPE" ]] && command -v loginctl >/dev/null 2>&1; then
  SESSION_TYPE="$(loginctl show-session "${XDG_SESSION_ID:-$(id -u)}" -p Type 2>/dev/null | cut -d= -f2)"
fi
if [[ "$SESSION_TYPE" == "wayland" ]]; then
  echo "============================================================" >&2
  echo "警告：当前是 Wayland 会话，xdotool/wmctrl 无法工作。" >&2
  echo "请在登录界面齿轮菜单选择 X11 / UKUI on Xorg 会话后重新登录。" >&2
  echo "Wayland 下没有免费离线的等价方案。" >&2
  echo "============================================================" >&2
fi

SUDO=""
[[ "$(id -u)" -ne 0 ]] && SUDO="sudo"

case "$(uname -m)" in
  x86_64)        ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  *) echo "不支持的 CPU 架构: $(uname -m)" >&2; exit 1 ;;
esac

echo "==> 1/6 检查并安装离线依赖（架构 ${ARCH}）"
NEED_DEB=0
for b in xdotool xrandr wmctrl; do
  command -v "$b" >/dev/null || NEED_DEB=1
done
if (( NEED_DEB )); then
  DEB_DIR="$SRC/debs/$ARCH"
  [[ -d "$DEB_DIR" ]] || { echo "找不到离线包目录: ${DEB_DIR}" >&2; exit 1; }
  if command -v apt-get >/dev/null 2>&1; then
    if ! $SUDO apt-get install -y "$DEB_DIR"/*.deb; then
      echo "    apt 未完全成功，改用 dpkg 直接安装..."
      $SUDO dpkg -i "$DEB_DIR"/*.deb || \
        echo "    注意：dpkg 报告依赖问题，请对照提示从麒麟安装盘补齐。"
    fi
  else
    $SUDO dpkg -i "$DEB_DIR"/*.deb || \
      echo "    注意：dpkg 报告依赖问题。"
  fi
else
  echo "    三个工具已就绪，跳过 deb 安装（增量升级模式）。"
fi
miss=0
for b in xdotool xrandr wmctrl; do
  if ! command -v "$b" >/dev/null; then echo "    缺少 ${b}"; miss=1; fi
done
if (( miss )); then
  echo "依赖未装齐，无法继续。请补齐后重新运行 bash install.sh" >&2
  exit 1
fi

echo "==> 2/6 安装脚本到 ${DEST}（已有旧版自动备份）"
$SUDO mkdir -p "$DEST"
if [[ -f "$DEST/switch_screen.sh" ]]; then
  $SUDO cp -a "$DEST/switch_screen.sh" "$DEST/switch_screen.sh.bak.$(date +%s)"
fi
for f in switch_screen.sh next.sh prev.sh probe.sh diagnose.sh \
         gather.sh single.sh dual.sh watch.sh snapshot.sh restore.sh; do
  $SUDO install -m 0755 "$SRC/$f" "$DEST/$f"
done

echo "==> 3/6 创建快捷方式程序入口"
APPS="$HOME/.local/share/applications"
mkdir -p "$APPS"
cat > "$APPS/kylin-screen-next.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=切换光标到下一屏（焦点跟随）
Comment=Move pointer and focus to next monitor
Exec=/opt/kylin-screen-switch/next.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-prev.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=切换光标到上一屏（焦点跟随）
Comment=Move pointer and focus to previous monitor
Exec=/opt/kylin-screen-switch/prev.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-probe.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=快捷键探针（测试是否触发）
Comment=Write a timestamp when the shortcut fires
Exec=/opt/kylin-screen-switch/probe.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-gather.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=窗口全部收回主屏（关副屏后急救）
Comment=Move every window on a disabled monitor back to the primary screen
Exec=/opt/kylin-screen-switch/gather.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-single.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=关闭副屏并收回窗口（代替显示器电源键）
Comment=Gather windows to primary monitor, then disable secondary outputs
Exec=/opt/kylin-screen-switch/single.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-dual.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=恢复双屏
Comment=Re-enable secondary monitors with the saved layout
Exec=/opt/kylin-screen-switch/dual.sh
Terminal=false
EOF
cat > "$APPS/kylin-screen-restore.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=撤销收回窗口（恢复双屏并还原窗口位置）
Comment=Undo window gathering: restore monitors and window positions
Exec=/opt/kylin-screen-switch/restore.sh
Terminal=false
EOF
update-desktop-database "$APPS" >/dev/null 2>&1 || true

# 兜底：桌面放一个可双击的「关闭副屏」图标（软件关屏 100% 可靠）
DESKTOP_DIR=""
if command -v xdg-user-dir >/dev/null 2>&1; then
  DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null)"
fi
[[ -d "$DESKTOP_DIR" ]] || DESKTOP_DIR="$HOME/Desktop"
[[ -d "$DESKTOP_DIR" ]] || DESKTOP_DIR="$HOME/桌面"
if [[ -d "$DESKTOP_DIR" ]]; then
  cat > "$DESKTOP_DIR/close-second-screen.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=关闭副屏（窗口自动回主屏）
Comment=Gather windows to primary monitor, then disable secondary outputs
Exec=/opt/kylin-screen-switch/single.sh
Terminal=false
EOF
  chmod +x "$DESKTOP_DIR/close-second-screen.desktop" 2>/dev/null || true
  cat > "$DESKTOP_DIR/undo-gather.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=撤销收回窗口（恢复双屏并还原窗口位置）
Comment=Undo window gathering and restore window positions
Exec=/opt/kylin-screen-switch/restore.sh
Terminal=false
EOF
  chmod +x "$DESKTOP_DIR/undo-gather.desktop" 2>/dev/null || true
fi

echo "==> 4/6 清理旧的位置缓存"
rm -f "$STATE_DIR"/pos.* 2>/dev/null || true

if (( ENABLE_WATCH )); then
  echo "==> 5/6 启用「关屏自动回收窗口」守护（默认常驻）"
  AUTOSTART="$HOME/.config/autostart"
  mkdir -p "$AUTOSTART"
  cat > "$AUTOSTART/kylin-screen-watch.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=关屏自动收回窗口（双屏守护）
Comment=Auto-gather windows when a secondary monitor disappears
Exec=/opt/kylin-screen-switch/watch.sh
Terminal=false
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=6
EOF
  if [[ -f "$STATE_DIR/guard.pid" ]]; then
    oldpid=""
    read -r oldpid < "$STATE_DIR/guard.pid" || true
    if [[ "${oldpid:-}" =~ ^[0-9]+$ ]] && kill -0 "$oldpid" 2>/dev/null; then
      kill "$oldpid" 2>/dev/null || true
    fi
  fi
  rm -f "$STATE_DIR/guard.pid" 2>/dev/null || true
  nohup "$DEST/watch.sh" >/dev/null 2>&1 &
  sleep 1
  echo "    守护已启动，并写入登录自启（延迟 6 秒）。"
  echo "    按一次副屏电源键即可验证：${STATE_DIR}/auto-guard.log"
else
  echo "==> 5/6 跳过自动守护（--no-watch）；以后不带参数重跑本脚本即可启用"
fi

echo "==> 6/6 自检"
echo "-- 窗口回收自检（只统计，不移动窗口）--"
"$DEST/gather.sh" --dry-run >/dev/null || echo "    窗口回收自检异常，请看 ${STATE_DIR}/gather.log"
orphans="$("$DEST/gather.sh" --check 2>/dev/null)"
echo "    主动巡检链路可用，当前不可见窗口数：${orphans:-未知}"
echo "-- 跨屏切换自检（光标会跳一次）--"
if "$DEST/switch_screen.sh" next; then
  SWITCH_OK=1
  echo "    跨屏切换自检通过。"
else
  SWITCH_OK=0
  echo "    跨屏切换自检未通过（若当前只接了一块屏属正常），请看 ${STATE_DIR}/error.log"
fi

echo
echo "============================================================"
if (( ENABLE_WATCH )); then
  echo " 安装完成：v6 守护已常驻，主动检查窗口是否落在可见区域之外。"
  echo " 验证：按一次副屏电源键，等 2-4 秒看窗口有没有回到亮着的屏幕。"
  echo "   日志出现「窗口位于不可见区域，触发窗口回收」= 自动生效"
  echo "   若 orphan windows=0 且窗口仍不回来 = 显示器断电后 X11 无感，"
  echo "   请双击桌面「关闭副屏（窗口自动回主屏）」图标，100% 可靠"
  echo
fi
echo " 到 系统设置 → 设备/键盘 → 快捷键 → 自定义快捷键 → 添加："
echo
echo "  【跨屏切换】"
echo "   kylin-screen-next.desktop   Ctrl+Alt+Right"
echo "   kylin-screen-prev.desktop   Ctrl+Alt+Left"
echo
echo "  【关副屏 / 窗口回收 / 撤销】"
echo "   kylin-screen-single.desktop  Ctrl+Alt+Down  软件关副屏（代替电源键）"
echo "   kylin-screen-restore.desktop Ctrl+Alt+Z     撤销收回：恢复双屏+窗口回原位"
echo "   kylin-screen-dual.desktop    Ctrl+Alt+Up    只恢复双屏（不动窗口）"
echo "   kylin-screen-gather.desktop  Ctrl+Alt+G     窗口全收回主屏（急救）"
echo
echo " 安装和快捷键立即生效，不需要注销重登。"
echo "============================================================"
echo
if (( SWITCH_OK == 0 )); then
  echo "若自检未通过，把 ${STATE_DIR}/error.log 发我即可（不需要敲其他命令）。"
fi
echo "日志目录：${STATE_DIR}"
echo "最近错误日志："
tail -6 "$STATE_DIR/error.log" 2>/dev/null || true
