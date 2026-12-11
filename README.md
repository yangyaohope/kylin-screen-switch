# 麒麟 V10 SP1 双屏工具集

免费、可全程离线安装的 Linux 双屏增强脚本集合，面向**银河麒麟桌面 V10 SP1**（基于 Ubuntu 20.04 focal）。

解决两件事：

1. **光标与焦点一起跨屏**：对齐 macOS 上 Hammerspoon 的效果。按快捷键后光标跳到另一块屏，同时把该屏上的窗口激活为活动窗口；之后 PageDown、空格、方向键、滚轮都作用在新屏幕上，而不是「只有鼠标过去、实际动作还在原屏」。
2. **关掉副屏后，那块屏上的窗口自动回到亮着的屏幕**，并且可以**一键撤销**，把窗口按原坐标放回原来的屏幕。

> 全部依赖已打包进仓库，`install.sh` 不需要联网、不需要 apt 源，x86_64 与 ARM64 都支持。

---

## 一、前提（重要）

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

## 二、快速开始

### 方式 A：下载成品包（推荐，内网/离线传递最方便）

到本仓库的 **Releases** 页下载下面这个文件（约 570 KB，只有一个分片）：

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

## 三、配置快捷键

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

## 四、实现要点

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

## 五、目录结构

```
kylin-screen-switch/
├── README.md                    本文件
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

## 六、日志与排错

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

## 七、版本与验证

当前为 **v6**。关键修复历程：

- v1 → v2：修正 xrandr 几何正则与 `set -u` 下未绑定变量导致的脚本崩溃；跨屏移动改为强制校验落点 + 三种方式兜底。
- v3 → v4：增加关屏事件监听守护（xrandr 输出数、屏宽、sysfs DRM、udev）。
- v5：实测发现显示器断电后事件根本不来，守护改为**主动巡检窗口可见性**，不再依赖「屏幕消失事件」。
- v6：补齐**撤销**——收回前存快照，撤销时恢复双屏并把窗口放回原位。

脚本在 macOS 上用 `xrandr` / `wmctrl` / `xdotool` 桩程序做过端到端模拟：跨屏切换、窗口收回、撤销还原、正常双屏不误触发、xrandr 短暂不可用、最小化窗口哨兵坐标等场景均通过；所有脚本通过 `bash -n` 语法检查，并扫描过「`$VAR` 后紧跟中文全角标点导致变量被吞」这类 bash 兼容性问题。

---

## 八、第三方组件声明

`debs/` 下是 Ubuntu 20.04 focal 官方仓库分发的开源二进制包，版权与许可证归各自上游所有（详见每个包内 `/usr/share/doc/<pkg>/copyright`），本仓库不对其主张权利。仓库根目录的 shell 脚本与文档为本项目编写。
