# 麒麟 V10 SP1 双屏工具集 | Kylin OS Dual-Monitor Toolkit for X11

> **一句话 / TL;DR**：给银河麒麟 V10 SP1 的**免费、可离线安装**双屏工具——用快捷键把「光标 + 键盘焦点」一起切到另一块屏；关掉副屏时把该屏上的窗口自动收回主屏，并可一键撤销还原。A free, fully offline dual-monitor / multi-monitor toolkit for Kylin OS V10 SP1 on X11, built with `xdotool`, `wmctrl` and `xrandr`.

解决两件事：

1. **光标与焦点一起跨屏**：对齐 macOS 上 Hammerspoon 的效果。按快捷键后光标跳到另一块屏，同时把该屏上的窗口激活为活动窗口；之后 PageDown、空格、方向键、滚轮都作用在新屏幕上，而不是「只有鼠标过去、实际动作还在原屏」。
2. **关掉副屏后，那块屏上的窗口自动回到亮着的屏幕**，并且可以**一键撤销**，把窗口按原坐标放回原来的屏幕。

> 全部依赖已打包进仓库，`install.sh` 不需要联网、不需要 apt 源，x86_64（amd64）与 ARM64（飞腾、鲲鹏）都支持，单个成品包不到 1 MB。

---

## English summary

**kylin-screen-switch** is a free, fully offline **dual-monitor / multi-monitor toolkit** for **Kylin OS (银河麒麟) Desktop V10 SP1** and other Ubuntu 20.04 focal-based X11 desktops. It fixes two problems the UKUI desktop does not handle:

1. **Moving the mouse is not enough.** On a multihead X11 setup, warping the pointer to the second screen leaves keyboard focus and scroll events on the old window. This project moves the cursor **and** activates a window on the target monitor, so PageDown, arrow keys and the mouse wheel act on the new screen — the behaviour Mac users get from **Hammerspoon**.
2. **Windows disappear when a monitor is turned off.** The windows are still alive, just drawn on the now-black screen; clicking the launcher only re-activates them. A resident guard detects orphaned windows via `xrandr` geometry, DRM sysfs connector status, udev hotplug events and direct window-geometry inspection, then moves them back to the remaining screen together with the pointer. An **undo** action re-enables dual-head mode and restores every window to its original monitor, position and size.

Built on `xdotool`, `wmctrl` and `xrandr`; ships with pre-downloaded `.deb` packages for **amd64** and **arm64** (FeiTeng / Kunpeng), installed by a single `bash install.sh` with no network access. **Wayland is not supported** — these X11 tools cannot work there; choose `X11` / `UKUI on Xorg` at login. If a display keeps its **EDID / HPD** asserted after power-off (common with VGA cables, KVM switches and adapters), the kernel reports nothing and fully passive auto-recovery is impossible; the included one-click software "turn off secondary monitor" action is the 100% reliable fallback.

Keywords: Kylin OS V10 SP1, 银河麒麟, UKUI, X11, dual monitor, multihead, focus follows mouse, mouse warp, xdotool mousemove, wmctrl, xrandr --off, monitor hotplug, EDID, HPD, window management, Hammerspoon alternative on Linux, offline installer, dpkg -i, arm64.

---

## 目录 / Contents

- [一、前提与环境要求 Requirements](#requirements)
- [二、快速开始 Quick start / offline install](#quickstart)
- [三、配置快捷键 Keyboard shortcuts](#shortcuts)
- [四、实现原理 How it works](#howitworks)
- [五、目录结构 Repository layout](#layout)
- [六、日志与排错 Logs & troubleshooting](#troubleshooting)
- [七、常见问题 FAQ](#faq)
- [八、版本与验证 Changelog & validation](#changelog)
- [九、相关术语 Related search terms](#terms)
- [十、第三方组件声明 Third-party components & references](#thirdparty)

详细使用说明见 [`docs/full-offline-bundle.md`](docs/full-offline-bundle.md)（完整离线包）与 [`docs/undo-increment.md`](docs/undo-increment.md)（撤销增量包）；成品包在 [`releases/`](releases/) 或 [Releases 页面](../../releases)。

---

<a id="requirements"></a>

## 一、前提与环境要求 Requirements

| 项目 | 要求 |
|---|---|
| 显示会话 | **必须是 X11**（登录界面齿轮菜单选 `X11` / `UKUI on Xorg`） |
| 系统 | 银河麒麟桌面 V10 SP1；其他基于 Ubuntu 20.04 focal 的 X11 桌面也可尝试 |
| CPU | x86_64（amd64）/ ARM64（飞腾、鲲鹏），两种架构的 deb 都在 `debs/` 下 |
| 网络 | 全程离线 |
| 费用 | 全部开源免费组件 |

Wayland 会话下 `xdotool` / `wmctrl` / `xrandr` 全部失效，目前没有免费、离线、免改系统组件的等价方案。确认方式：

```bash
echo $XDG_SESSION_TYPE
loginctl show-session $XDG_SESSION_ID -p Type
```

输出 `wayland` 时需要退出登录、选择 X11 会话后重新登录（**只有这一步需要重登**，安装和配快捷键都是即时生效）。

---

<a id="quickstart"></a>

## 二、快速开始 Quick start / offline install

### 方式 A：下载成品包（推荐，内网/离线传递最方便）

到本仓库的 **Releases** 页下载下面这个文件（约 570 KB，只有一个分片，小于 100 MB）：

```
kylin-screen-switch-offline-final.tar.gz.part001
```

在麒麟机器上：

```bash
cat kylin-screen-switch-offline-final.tar.gz.part001 > kylin-screen-switch-offline-final.tar.gz
shasum -a 256 -c kylin-screen-switch-offline-final.tar.gz.part001.sha256 2>/dev/null || \
  sha256sum -c kylin-screen-switch-offline-final.tar.gz.part001.sha256
tar xzf kylin-screen-switch-offline-final.tar.gz
cd kylin-screen-switch
bash install.sh
```

`releases/` 目录里也存放了同一份成品包与校验文件，可直接从仓库页面下载。

另一个小包 `kylin-screen-undo.tar.gz.part001`（约 10 KB）**只用于已装过旧版的机器增量升级**到 v6（补上「撤销收回窗口」），新机器不需要。

### 方式 B：直接 clone 本仓库

```bash
git clone https://github.com/yangyaohope/kylin-screen-switch.git
cd kylin-screen-switch
bash install.sh
```

`install.sh` 会自动完成：

1. 按需安装对应架构的离线 `.deb`（已装齐则跳过，不触发联网）；
2. 把 11 个运行时脚本装到 `/opt/kylin-screen-switch/`（旧版自动备份）；
3. 生成 7 个 `.desktop` 快捷方式入口，并在桌面放一对可双击图标：「关闭副屏」与「撤销收回窗口」；
4. 清理旧的位置缓存；
5. **默认启用关屏自动回收守护**，写入登录自启并立即启动；
6. 自检：窗口回收只统计不移动、主动巡检链路、跨屏切换实际跳一次。

不想启用守护：`bash install.sh --no-watch`；之后不带参数重跑即可恢复。

---

<a id="shortcuts"></a>

## 三、配置快捷键 Keyboard shortcuts

**系统设置 → 设备/键盘 → 快捷键 → 自定义快捷键 → 添加**

麒麟 SP1 的添加窗口是「程序 / 名称 / 按键」三栏，**「程序」栏只能选 `.desktop` 文件，不能直接填 shell 命令**；「按键」栏不要手打文字，点进去后**实际按下**组合键。

| 用途 | 程序（`.desktop` 文件名） | 建议按键 |
|---|---|---|
| 切换光标到下一屏 | `kylin-screen-next.desktop` | `Ctrl+Alt+Right` |
| 切换光标到上一屏 | `kylin-screen-prev.desktop` | `Ctrl+Alt+Left` |
| 软件关副屏（推荐替代电源键） | `kylin-screen-single.desktop` | `Ctrl+Alt+Down` |
| **撤销收回窗口**（恢复双屏 + 窗口回原位） | **`kylin-screen-restore.desktop`** | **`Ctrl+Alt+Z`** |
| 只恢复双屏（不动窗口） | `kylin-screen-dual.desktop` | `Ctrl+Alt+Up` |
| 窗口全收回主屏（急救） | `kylin-screen-gather.desktop` | `Ctrl+Alt+G` |
| 快捷键探针（仅排错） | `kylin-screen-probe.desktop` | 任意测试键 |

`.desktop` 文件位于 `~/.local/share/applications/`。文件选择器看不到 `.local` 时按 `Ctrl+L` 输入完整路径。提示按键被占用就换成 `Ctrl+Shift+...` 或 `Super+Alt+...`。

关屏相关的入口平时不必按：桌面那对图标双击即可，不用记快捷键。

---

<a id="howitworks"></a>

## 四、实现原理 How it works

### 跨屏切换为什么不是「只移鼠标」

1. `xrandr --query` 读取各显示器分辨率与偏移，按左→右、上→下排序。几何解析使用字符类 `[x+]`，能正确处理 `1920x1080+1920+0` 这类带偏移的输出（写成 `"x+"` 会被 awk 当成正则「一个或多个字母 x」，是一个真实踩过的坑）。
2. 记录每块屏上次的光标位置到 `~/.cache/kylin-screen-switch/pos.N`，切回来时优先恢复。
3. 移动后**强制读回光标坐标校验**落点，三种方式依次兜底：`mousemove --screen N` 相对坐标 → 绝对坐标重试 → 分步 `mousemove_relative` 模拟真实鼠标穿过跨屏边界。
4. `wmctrl` 按**目标屏幕矩形**找出该屏窗口并激活，不会误激活原屏窗口；指针与键盘焦点都到了新屏，滚轮和 PageDown 自然作用在新屏上。

### 关屏后窗口为什么会「消失」

按显示器**物理电源键**时，窗口其实还活着，坐标仍在副屏区域，只是被画在黑屏上。点击启动器只是**激活已有窗口**、不会重新定位，所以点了也没反应；滚轮、PageDown 同理。

关键在于**有没有可观测的信号**：

- 多数 HDMI / DP 显示器断电会拉低 HPD，内核报断开，`xrandr` 里输出变 `disconnected`、屏宽缩小，`/sys/class/drm/card*-*/status` 也变 `disconnected`。**UKUI 收到事件后只缩小桌面，不负责把窗口搬回剩下的屏幕** —— 这才是窗口「不见了」的直接原因。
- 部分 VGA，或 EDID 由独立供电保持的型号（中间有 KVM、切换器、转接头时更常见），断电后 X11 与内核**三路信号都不变**。此时 Linux 层面真的没有任何事件可感知，纯被动自动回收做不到。

`watch.sh` 每 1 秒一轮，三条路径：

| 路径 | 动作 |
|---|---|
| 状态快速路径 | 屏宽 / 已启用输出数 / DRM `connected` / `enabled` 任一变少 → 立即回收 |
| **主动巡检（核心）** | 每 2 轮调用 `gather.sh --check`，统计落在「当前已启用输出矩形」之外的窗口；连续 2 次命中才动作，动作后冷却 5 轮 |
| udev 内核事件 | 事件到达时提高巡检频率，并把 sysfs 摘要写入日志 |

| 硬件情况 | X11 / 内核表现 | 能否自动回收 |
|---|---|---|
| HPD 正常拉低 | 输出消失、屏宽缩小 | 能（快速路径 + 巡检双保险） |
| 事件被漏掉 / 守护启动时副屏已关 | 只剩一块屏但无变化事件 | **能**（主动巡检） |
| EDID/HPD 完全保留 | `xrandr` 和 sysfs 都仍认为双屏都在 | **不能**，Linux 完全无法感知 |

**诚实结论**：第三种情况不要再改守护了，可观测信号已穷举（xrandr 输出数、屏宽、sysfs DRM、udev、窗口坐标）。两个 100% 可靠的替代动作，同样只需一下：

- 双击桌面「**关闭副屏（窗口自动回主屏）**」图标，或按 `Ctrl+Alt+Down`：`single.sh` 先收窗口和光标，再 `xrandr --output <副屏> --off` 自己制造 X11 事件，一样黑屏省电，窗口不丢；
- 或把副屏改成 **HDMI / DP 直连主机**，去掉 VGA、KVM、切换器和转接头，HPD 一拉低现有守护立即自动生效，脚本一行都不用改。

### 撤销不是「只把屏幕打开」

`single.sh` / `gather.sh` 在**真正移动窗口之前**调用 `snapshot.sh`，把每个窗口的 `id desktop x y w h 是否最大化` 写成快照。点「撤销收回窗口」或按 `Ctrl+Alt+Z`，`restore.sh` 先恢复双屏输出，再按快照把窗口放回原来的屏幕、坐标、尺寸（原本最大化的仍最大化），已关闭的窗口自动跳过。

`Ctrl+Alt+Up`（`dual.sh`）**只恢复屏幕输出、窗口仍留在主屏**，不是完整撤销。快照只在「多屏 + 确实有窗口在副屏」时写入，安装自检与守护巡检不写快照，可重复撤销。

---

<a id="layout"></a>

## 五、目录结构 Repository layout

```
kylin-screen-switch/
├── README.md                    本文件（中英双语）
├── install.sh                   一键安装 + 自检（自动识别 amd64 / arm64）
├── switch_screen.sh             跨屏切换核心脚本
├── next.sh / prev.sh            无参数包装，供快捷方式调用
├── gather.sh                    窗口收回主屏；--dry-run / --check 供自检与巡检
├── snapshot.sh / restore.sh     窗口布局快照与撤销
├── single.sh / dual.sh          软件关副屏 / 只恢复屏幕输出
├── watch.sh                     默认常驻守护：主动巡检 + 状态/udev 快速路径
├── probe.sh / diagnose.sh       快捷键探针、一键诊断
├── debs/amd64/ · debs/arm64/    离线依赖（各 5 个 deb）
├── docs/
│   ├── full-offline-bundle.md   完整离线包详细使用说明与排错
│   └── undo-increment.md        撤销增量包说明
├── releases/                    两个成品包 + 各自的 SHA256 校验文件
└── SHA256SUMS                   仓库内所有文件的校验清单
```

离线 `.deb` 取自 Ubuntu 20.04 focal 官方源，已逐个与官方 `Packages` 索引的 SHA256 核对：

| 包 | 作用 |
|---|---|
| `xdotool_3.20160805.1-4` | 模拟鼠标移动、读取光标位置、激活窗口 |
| `libxdo3_3.20160805.1-4` | xdotool 运行库 |
| `wmctrl_1.07-7build1` | 按几何位置查找、移动、激活窗口 |
| `x11-xserver-utils_7.7+8` | 提供 `xrandr` |
| `libxmu6_1.1.3-0ubuntu1` | wmctrl / xrandr 依赖 |

校验方式（clone 后或解包后均可）：

```bash
shasum -a 256 -c SHA256SUMS        # macOS
sha256sum -c SHA256SUMS            # Linux
```

---

<a id="troubleshooting"></a>

## 六、日志与排错 Logs & troubleshooting

所有日志在 `~/.cache/kylin-screen-switch/`：

| 文件 | 内容 |
|---|---|
| `auto-guard.log` | 守护基线、状态变化、孤儿窗口巡检、udev 摘要、心跳 |
| `gather.log` | 每个窗口的旧/新坐标、回收结果、快照与撤销记录 |
| `error.log` | 跨屏切换的错误、环境变量、移动方式、落点 |
| `last-switch.log` | 成功切换记录 |
| `diagnose.log` | `diagnose.sh` 一键诊断结果 |
| `shortcut-probe.log` | 快捷键触发探针记录 |
| `uevents.log` | udev 内核 drm 事件原始输出 |
| `layout.env` / `window-layout.snapshot` / `guard.pid` | 双屏布局 / 撤销快照 / 守护进程号 |

- **关屏后窗口没回来**：先等 2–4 秒；看 `auto-guard.log` 的 `orphan windows`。一直 `=0` 且窗口不回来 → 属于上表第三种硬件情况，用桌面图标或 `Ctrl+Alt+Down`。心跳是每 2 分钟一行，关屏当下没有新行属正常，不能据此判断守护死活。
- **快捷键没反应**：把 `kylin-screen-probe.desktop` 临时绑到测试键，按几次看 `shortcut-probe.log` 有无时间戳。
- **光标跳了但 PageDown 还在原屏**：看 `error.log` 末尾 `winid=`，`<none>` 说明目标屏没有可激活窗口。
- **跨屏自检未通过**：确认是 X11 会话，运行 `/opt/kylin-screen-switch/diagnose.sh`；安装时只接了一块屏，此项失败属正常。

---

<a id="faq"></a>

## 七、常见问题 FAQ

**Q：Wayland 会话能用吗？**
A：不能。`xdotool`、`wmctrl`、`xrandr` 都是 X11 工具，在 Wayland 下无法控制窗口与指针。登录界面选择 `X11` / `UKUI on Xorg` 后重新登录即可，脚本本身不需要修改。

**Q：关掉显示器电源后，窗口为什么没有自动回到主屏？**
A：先看 `~/.cache/kylin-screen-switch/auto-guard.log`。若 `orphan windows` 一直为 0，且 `xrandr --query` 与 `/sys/class/drm/*/status` 在关屏前后都不变，说明该显示器断电后 EDID / HPD 仍被保持（常见于 VGA、KVM 切换器、转接头），Linux 没有任何事件可感知。可观测信号已穷举，被动全自动在此硬件条件下做不到。改用桌面「关闭副屏」图标或 `Ctrl+Alt+Down`，或把副屏换成 HDMI / DP 直连。

**Q：不联网、内网机器能装吗？**
A：能。`debs/amd64/` 与 `debs/arm64/` 里已经放好 5 个依赖的 `.deb`，`install.sh` 优先用本地 `apt-get install` / `dpkg -i`，不访问网络。成品包不到 1 MB，只有一个分片，方便摆渡。

**Q：支持飞腾、鲲鹏等 ARM 机器吗？**
A：支持。`install.sh` 用 `uname -m` 判断 amd64 / arm64，自动选对应目录的 deb。

**Q：和 macOS 上的 Hammerspoon 是什么关系？**
A：不是移植，而是用 X11 工具复现同一个效果：切换后不只是光标过去，键盘焦点与滚轮也落在目标屏。Hammerspoon 依赖 macOS Accessibility API，Linux 上这里用 `xdotool` + `wmctrl` + `xrandr` 实现。

**Q：只移动了光标，翻页和滚轮还在原屏，怎么排查？**
A：看 `error.log` 末尾的 `winid=`。若为 `<none>`，说明目标屏在那个位置没有可激活的窗口——先在该屏放一个窗口，或确认 `wmctrl -lG` 能列出它。

**Q：怎么把收回的窗口放回副屏？**
A：按 `Ctrl+Alt+Z` 或双击桌面「撤销收回窗口」图标。`Ctrl+Alt+Up` 只恢复屏幕输出、不动窗口位置，不是完整撤销。

**Q：Ubuntu / 其他 Linux 发行版能用吗？**
A：主要针对银河麒麟 V10 SP1（UKUI）验证，但依赖来自 Ubuntu 20.04 focal，任何 X11 多屏桌面理论上都可用；快捷键配置入口和 `.desktop` 路径需按发行版调整。

**Q：安装后需要注销重新登录吗？**
A：不需要。deb 安装、脚本部署、快捷键绑定都是即时生效；只有从 Wayland 切到 X11 会话才需要重新登录。

---

<a id="changelog"></a>

## 八、版本与验证 Changelog & validation

当前为 **v6**。关键修复历程：

- v1 → v2：修正 xrandr 几何正则与 `set -u` 下未绑定变量导致的脚本崩溃；跨屏移动改为强制校验落点 + 三种方式兜底。
- v3 → v4：增加关屏事件监听守护（xrandr 输出数、屏宽、sysfs DRM、udev）。
- v5：实测发现显示器断电后事件根本不来，守护改为**主动巡检窗口可见性**，不再依赖「屏幕消失事件」。
- v6：补齐**撤销**——收回前存快照，撤销时恢复双屏并把窗口放回原位。

脚本在 macOS 上用 `xrandr` / `wmctrl` / `xdotool` 桩程序做过端到端模拟：跨屏切换、窗口收回、撤销还原、正常双屏不误触发、xrandr 短暂不可用、最小化窗口哨兵坐标等场景均通过；所有脚本通过 `bash -n` 语法检查，并扫描过「`$VAR` 后紧跟中文全角标点导致变量被吞」这类 bash 兼容性问题。

---

<a id="terms"></a>

## 九、相关术语 Related search terms

本项目的常见叫法与相关问题，便于检索：

- 中文：银河麒麟 V10 SP1、麒麟操作系统、国产操作系统、信创桌面、UKUI、双屏 / 多屏 / 扩展模式、光标跨屏、焦点跟随鼠标、翻页滚动到另一屏、关屏后窗口不见、显示器热插拔、窗口自动回主屏、撤销窗口移动、离线安装、离线依赖包、飞腾 / 鲲鹏 ARM64。
- English: Kylin OS dual monitor, multihead X11, focus follows mouse across screens, move mouse pointer to second monitor with keyboard focus, xdotool mousemove --screen, wmctrl activate window on monitor, xrandr --output --off, monitor hotplug / HPD / EDID not detected, rescue off-screen windows Linux, Hammerspoon alternative for Linux, offline .deb installer, Ubuntu 20.04 focal, Wayland not supported.

---

<a id="thirdparty"></a>

## 十、第三方组件声明 Third-party components & references

`debs/` 下是 Ubuntu 20.04 focal 官方仓库分发的开源二进制包，版权与许可证归各自上游所有（详见每个包内 `/usr/share/doc/<pkg>/copyright`），本仓库不对其主张权利。仓库根目录的 shell 脚本与文档为本项目编写。

相关工具与文档：

- [xdotool](https://github.com/jordansissel/xdotool) — X11 鼠标/键盘模拟与窗口操作
- [Ubuntu packages: wmctrl](https://packages.ubuntu.com/focal/wmctrl) / [xdotool](https://packages.ubuntu.com/focal/xdotool) — 本仓库离线 deb 的来源
- [ArchWiki: xrandr](https://wiki.archlinux.org/title/Xrandr) — RandR 多屏布局参考
- [Hammerspoon](https://www.hammerspoon.org/) — macOS 上对应的效果参照

如果这个项目帮到你，欢迎点个 Star，方便更多遇到同样问题的人搜到它；问题与改进建议请提 Issue。
