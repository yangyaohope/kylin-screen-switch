# 麒麟 V10 SP1 双屏工具集 —— 完整离线安装包（最终版 v6）

这一个包已包含全部历史修复，**全新机器**一次装好，无需再打任何补丁；已装过旧版的机器也可以直接跑，会自动跳过 deb、只升级脚本。

包含三组功能：

1. **光标 + 焦点跨屏切换**：对齐 macOS 上的 Hammerspoon。按快捷键后光标跳到另一块屏，并且该屏上的窗口成为活动窗口；随后 PageDown、空格、方向键、滚轮都作用在新屏上，而不是只把鼠标移过去。
2. **关掉副屏后窗口自动回主屏**：v5 起守护**不再依赖「屏幕消失事件」**，改为主动巡检「有没有窗口落在当前可见区域之外」，发现即收回。实测日志表明很多显示器断电后 X11 状态根本不变，v4 会一直等不到事件；v5 覆盖了这种情况。
3. **撤销收回窗口（v6 新增）**：收回前自动保存每个窗口的原屏幕、坐标、尺寸和最大化状态；按一下撤销即恢复双屏并把窗口放回原位，`dual.sh` 只恢复屏幕、不动窗口的缺口由此补齐。

---

## 一、前提（重要）

| 项目 | 要求 |
|---|---|
| 显示会话 | **必须是 X11**（登录界面齿轮菜单选 `X11` / `UKUI on Xorg`） |
| 系统 | 银河麒麟桌面 V10 SP1（基于 Ubuntu 20.04 focal） |
| CPU | x86_64（amd64）或 ARM64（飞腾/鲲鹏），包内两种架构的 deb 都有 |
| 网络 | **全程可离线**，不需要 apt 联网 |
| 费用/许可 | 全部 GPL/开源免费软件 |
| 体积 | 压缩后不到 1 MB，远小于 100 MB |

> Wayland 会话下 X11 工具全部失效，目前没有免费、离线、免改系统组件的等价方案。安装脚本会检测并警告。

确认会话类型：

```bash
echo $XDG_SESSION_TYPE
loginctl show-session $XDG_SESSION_ID -p Type
```

若输出 `wayland`，退出登录并选择 X11 会话后重登。

---

## 二、包内容

```
kylin-screen-switch/
├── install.sh              一键安装 + 自检（自动识别 amd64 / arm64）
├── switch_screen.sh        跨屏切换核心脚本（最终修复版）
├── next.sh / prev.sh       无参数包装，供快捷方式调用
├── gather.sh               把游离窗口全部收回主屏；--check 供守护巡检
├── snapshot.sh             收回前保存窗口原始布局（供撤销）
├── restore.sh              撤销：恢复双屏 + 按快照把窗口放回原位
├── single.sh               关闭副屏并收拢窗口（代替显示器电源键）
├── dual.sh                 按保存的布局恢复双屏（不还原窗口位置）
├── watch.sh                默认常驻：主动巡检窗口可见性 + 关屏信号快速路径
├── probe.sh                快捷键触发探针（排错用）
├── diagnose.sh             一键收集诊断信息（排错用）
├── debs/
│   ├── amd64/              x86_64 机器使用
│   └── arm64/              ARM 机器使用
├── SHA256SUMS              包内文件校验
└── README.md
```

离线 `.deb`（取自 Ubuntu 20.04 focal 官方源，已逐个核对 SHA256）：

| 包 | 作用 |
|---|---|
| `xdotool_3.20160805.1-4` | 模拟鼠标移动、读取光标位置、激活窗口 |
| `libxdo3_3.20160805.1-4` | xdotool 运行库 |
| `wmctrl_1.07-7build1` | 按几何位置查找、移动、激活窗口 |
| `x11-xserver-utils_7.7+8` | 提供 `xrandr`（多数系统已预装） |
| `libxmu6_1.1.3-0ubuntu1` | wmctrl / xrandr 依赖（多数系统已预装） |

---

## 三、新机器安装：只有一条命令

```bash
tar xzf kylin-screen-switch-offline-final.tar.gz
cd kylin-screen-switch
bash install.sh
```

`install.sh` 自动完成：

1. **按需**安装对应架构的离线 deb（已装齐则跳过，不会触发 apt 联网）；
2. 安装全部 11 个脚本到 `/opt/kylin-screen-switch/`（旧版自动备份）；
3. 生成 7 个 `.desktop` 快捷方式入口，并在桌面放一对可双击图标：「关闭副屏」与「撤销收回窗口」；
4. 清理旧的位置缓存；
5. **默认启用关屏自动回收守护**：停掉旧实例、启动新守护、写入登录自启（延迟 6 秒）；
6. 自检：窗口回收只统计不移动、主动巡检链路、跨屏切换实际跳一次。

安装本身**立即生效，不需要注销重登**（只有从 Wayland 切换到 X11 会话才需要重登）。
不想启用守护时用 `bash install.sh --no-watch`；之后不带参数重跑即可启用。

**装完按一次副屏电源键做验证**，看 `~/.cache/kylin-screen-switch/auto-guard.log`，判据见第六节。

---

## 四、配置快捷键

**系统设置 → 设备/键盘 → 快捷键 → 自定义快捷键 → 添加**

麒麟 SP1 的添加窗口是「程序 / 名称 / 按键」三栏，**「程序」栏只能选 `.desktop` 文件，不能直接填 shell 命令**：

| 用途 | 程序（.desktop 文件名） | 建议按键 |
|---|---|---|
| 切换光标到下一屏 | `kylin-screen-next.desktop` | `Ctrl+Alt+Right` |
| 切换光标到上一屏 | `kylin-screen-prev.desktop` | `Ctrl+Alt+Left` |
| 软件关副屏（兜底/推荐替代电源键） | `kylin-screen-single.desktop` | `Ctrl+Alt+Down` |
| **撤销收回窗口（恢复双屏 + 窗口回原位）** | **`kylin-screen-restore.desktop`** | **`Ctrl+Alt+Z`** |
| 只恢复双屏（不动窗口） | `kylin-screen-dual.desktop` | `Ctrl+Alt+Up` |
| 窗口全收回主屏（急救） | `kylin-screen-gather.desktop` | `Ctrl+Alt+G` |
| 快捷键探针（仅排错） | `kylin-screen-probe.desktop` | 任意测试键 |

> 关屏相关的几个入口**平时不必按**：守护已自动处理。它们也可直接在开始菜单/应用列表里点击运行，不绑定快捷键也能用。桌面上的「关闭副屏」和「撤销收回窗口」是一对，双击即可，不用记快捷键。

- 「程序」栏点「选择」，到 `~/.local/share/applications/` 里选对应文件；看不到 `.local` 时按 `Ctrl+L` 输入完整路径，把 `~` 换成家目录绝对路径。
- 「按键」栏不要手打文字，鼠标点进去后**实际按下**组合键。
- 提示被占用时改用 `Ctrl+Shift+...` 或 `Super+Alt+...`。
- 配置好**立即生效**，无需重配、无需注销。

---

## 五、功能一：跨屏切换的原理

1. `xrandr --query` 读取各显示器分辨率与偏移，按左→右、上→下排序（几何解析使用字符类 `[x+]`，能正确处理 `1920x1080+1920+0` 这类带偏移的输出）。
2. `xdotool getmouselocation` 判断光标当前所在屏，并把位置记入 `~/.cache/kylin-screen-switch/pos.N`；切回来时优先恢复该屏上次位置。
3. 移动光标时采用三种方式并**强制校验落点**：`mousemove --screen N` 屏幕相对坐标 → 绝对坐标重试 → 分步 `mousemove_relative` 模拟真实鼠标穿过跨屏边界。
4. `wmctrl` 按**目标屏幕矩形**找出该屏窗口并激活（不会误激活原屏窗口），兜底用 `xdotool` 窗口几何。
5. 指针位置和键盘焦点都到了新屏，滚轮与 PageDown/空格/方向键自然作用在新屏窗口上。

---

## 六、功能二：关掉副屏后窗口自动回主屏

### 为什么窗口会「消失」

按显示器**物理电源键**时，窗口其实还活着：坐标仍留在副屏区域，只是被画在黑屏上；点击启动器只是**激活已有窗口**、不会重新定位，所以点了没反应；滚轮与 PageDown 同理。

关键在于**有没有可观测的信号**。常见说法「显示器断电后 EDID 一定保留」并不准确：

- 多数 HDMI / DP 显示器断电会拉低 HPD（热插拔检测），内核报断开：`xrandr --query` 里该输出变 `disconnected` / 几何消失，X screen 宽度缩小，`/sys/class/drm/card*-*/status` 也变 `disconnected`。
- **UKUI 收到事件后只缩小桌面，不负责把窗口搬回剩下的屏幕** —— 这才是窗口「不见了」的直接原因。
- 少数显示器（部分 VGA，或 EDID 由独立供电保持的型号）断电后三路信号都不变，Linux 层面就真的没有事件可感知，纯被动自动回收做不到。

### 自动守护（v5 默认启用）

**v5 的关键改动**：v4 只等「状态变少」事件。实测日志里按电源键后一条「变少」都没有
（只有 `1920 -> 3840` 的开屏记录），守护于是一次都没触发。v5 增加**绝对判定**：
不管有没有事件、守护何时启动，只要窗口中心落在「当前所有已启用输出矩形」之外，
就说明它已经看不见了，直接收回。

`watch.sh` 每 1 秒一轮，三条路径：

| 路径 | 动作 |
|---|---|
| 状态快速路径 | 屏宽 / 已启用输出数 / DRM `connected` / `enabled` 任一变少 → 立即回收 |
| **主动巡检（核心）** | 每 2 轮调用 `gather.sh --check`，统计不可见窗口数；连续 2 次命中才动作，动作后冷却 5 轮 |
| udev 内核事件 | 事件到达时提高巡检频率，并把 sysfs 的 `status/enabled/dpms` 摘要写入日志 |

三种硬件情况：

| 情况 | X11 / 内核表现 | v5 能否自动回收 |
|---|---|---|
| HPD 正常拉低 | 输出消失、屏宽缩小 | 能（快速路径 + 巡检双保险） |
| 事件被漏掉 / 守护启动时副屏已关 | 只剩一块屏，但无变化事件 | **能**（v5 新增的巡检） |
| EDID/HPD 完全保留 | `xrandr` 和 sysfs 都仍认为双屏都在 | 不能，Linux 完全无法感知；用下面兜底 A |

防误伤：正常双屏时副屏窗口中心落在第二个输出矩形内，不会被当成孤儿；`xrandr` 暂时读不到
（会话未就绪/锁屏）跳过本轮；跳过桌面/面板/dock 与最小化窗口的 `-32000` 哨兵坐标；
单实例（`guard.pid`）；布局「增加」时不动作；每 2 分钟一行心跳。

**验证方法**：装完**直接按一次副屏电源键，等 2–4 秒看窗口有没有回到亮着的屏幕**，
不用敲命令。需要排查时再看 `~/.cache/kylin-screen-switch/auto-guard.log`：

- 出现 `窗口位于不可见区域，触发窗口回收（主动巡检）` 或 `检测到副屏消失信号` → 自动生效；
- `orphan windows=0` 且窗口仍不回来 → 属于第三种硬件情况，请双击桌面
  「关闭副屏（窗口自动回主屏）」图标，或按 `Ctrl+Alt+Down`；
- `orphan windows` 一直 >0 却没触发 → 把日志发我，调整确认阈值或冷却。

关闭守护：删除 `~/.config/autostart/kylin-screen-watch.desktop`，并结束当前进程；以后不带参数重跑 `install.sh` 即可恢复。

### 兜底 A：软件关屏 —— `Ctrl+Alt+Down`（100% 可靠）

`single.sh` 依次：保存双屏布局到 `layout.env` → 调用 `gather.sh` 收拢窗口和光标 → `xrandr --output <副屏> --off` 让 X server 真正禁用输出。它自己制造了 X11 事件，不依赖显示器硬件行为，**100% 可靠**。安装时会在桌面生成「关闭副屏（窗口自动回主屏）」图标，双击即可，不用记快捷键。重复执行不会覆盖已保存布局。按 `Ctrl+Alt+Up` 恢复（按保存几何还原，失败兜底 `xrandr --auto`）。

### 兜底 B：急救 —— `Ctrl+Alt+G`

`gather.sh` 把中心点不在主屏矩形内的所有窗口逐个搬回主屏：跳过桌面/面板/dock，保持原尺寸（超出主屏自动缩放，原本最大化的搬回后仍最大化），移动后强制校验落点（失败用 `xdotool` 再试），**光标一起拉回主屏**。即使副屏输出已被禁用、只剩一块屏，急救依然有效。支持 `--dry-run` 只统计不移动、`--check` 输出不可见窗口数（守护巡检用）。

### 兜底 C：撤销收回窗口 —— `Ctrl+Alt+Z`（v6 新增）

`single.sh` / `gather.sh` 在**真正移动窗口之前**会调用 `snapshot.sh`，把每个窗口的
`id desktop x y w h 是否最大化` 写到 `~/.cache/kylin-screen-switch/window-layout.snapshot`。

点桌面「撤销收回窗口」图标或按 `Ctrl+Alt+Z`，`restore.sh` 会：

1. 若副屏输出尚未启用，先调用 `dual.sh` 恢复双屏（否则窗口搬回副屏坐标仍不可见）；
2. 按快照把每个窗口放回**原来的屏幕、坐标、尺寸**；原本最大化的重新最大化；
3. 已经关掉的窗口自动跳过；光标保持不动，仍留在你正在使用的屏幕上。

快照只在「当前是多屏」且「确实有窗口位于主屏之外」时写入，所以重复按「关闭副屏」、
或守护在单屏状态下触发回收，都不会用「窗口已全挤在主屏」的状态覆盖掉有效快照。
`--dry-run` / `--check`（安装自检、守护高频巡检）不写快照。快照保留，可重复撤销；
下一次「收回」会写入新快照覆盖。

> 区别：`Ctrl+Alt+Up`（`dual.sh`）**只恢复屏幕输出，窗口仍留在主屏**；
> `Ctrl+Alt+Z`（`restore.sh`）是完整的撤销，窗口也回原位。

### 不装任何东西的临时办法

- 系统设置 → 显示 → 把该显示器设为「关闭 / 禁用」；
- 或 `Alt+Tab` 切到那个窗口 → `Alt+F7`（或 `Alt+空格` → 移动）→ 方向键拖回主屏，多个窗口要重复。

### 可选环境变量

| 变量 | 作用 | 默认 |
|---|---|---|
| `KSS_PRIMARY` | 手动指定主屏输出名 | 自动（`primary` / 最左上） |
| `KSS_WATCH_INTERVAL` | 守护采集间隔（秒） | `1` |
| `KSS_SWEEP_EVERY` | 常态每隔几轮巡检一次窗口 | `2` |
| `KSS_ORPHAN_CONFIRM` | 连续几次发现不可见窗口才动作 | `2` |
| `KSS_GUARD_COOLDOWN` | 一次回收后冷却几轮 | `5` |
| `KSS_DRM_ROOT` | DRM sysfs 根目录 | `/sys/class/drm` |
| `KSS_GUARD_MAX_TICKS` | 守护最多循环几次后退出，`0`=常驻（调试用） | `0` |

---

## 七、日志与排错

| 文件 | 内容 |
|---|---|
| `~/.cache/kylin-screen-switch/auto-guard.log` | 守护基线、状态变化、孤儿窗口巡检、udev 摘要、是否触发、心跳 |
| `~/.cache/kylin-screen-switch/uevents.log` | udev 内核 drm 事件原始输出 |
| `~/.cache/kylin-screen-switch/gather.log` | 每个窗口的旧/新坐标、回收结果、关屏/恢复记录 |
| `~/.cache/kylin-screen-switch/guard.pid` | 当前守护进程号（退出时自动删除） |
| `~/.cache/kylin-screen-switch/layout.env` | 关副屏前保存的双屏布局 |
| `~/.cache/kylin-screen-switch/window-layout.snapshot` | 收回窗口前的原始窗口位置（撤销用） |
| `~/.cache/kylin-screen-switch/last-switch.log` | 成功切换记录 |
| `~/.cache/kylin-screen-switch/error.log` | 跨屏切换的错误、环境变量、移动方式、落点 |
| `~/.cache/kylin-screen-switch/diagnose.log` | `diagnose.sh` 的一键诊断结果 |
| `~/.cache/kylin-screen-switch/shortcut-probe.log` | 快捷键触发探针记录 |

- **关屏后窗口没自动回来**：先等 2–4 秒；仍不回来看 `auto-guard.log` 的 `orphan windows` 值。>0 且已触发但没搬回来 → 看 `gather.log`；一直 =0 且窗口不回来 → 显示器断电后 X11 完全无感，双击桌面「关闭副屏」图标或按 `Ctrl+Alt+Down`。
- **撤销后窗口没回副屏**：看 `gather.log` 里有无 `snapshot: 已保存 N 个窗口` 和 `restore 0x... -> (x,y,w,h)`；提示「没有可撤销的窗口快照」说明这次收回之前没生成快照（例如快照被手动清理过），此时只会恢复双屏。
- **守护好像没在跑**：看 `auto-guard.log` 有无 `alive` 心跳；不带参数重跑 `bash install.sh`。
- **跨屏自检未通过**：先确认是 X11 会话；运行 `/opt/kylin-screen-switch/diagnose.sh`。若安装时只接了一块屏，此项失败属正常。
- **快捷键没反应**：临时把 `kylin-screen-probe.desktop` 绑到测试键，按几次后看 `shortcut-probe.log` 有无时间戳。
- **光标跳了但 PageDown 还在原屏**：看 `error.log` 末尾 `winid=`，`<none>` 说明目标屏没有可激活窗口。
- **依赖报错**：`apt` 在离线环境可能尝试联网，脚本会自动回退 `dpkg -i`；若仍缺库，从麒麟安装镜像补齐。

---

## 八、安装包拆分

整个 bundle 压缩后不到 1 MB，小于 100 MB，因此只有一个分片：

```
kylin-screen-switch-offline-final.tar.gz.part001
```

若后续包变大，可继续按 100 MB 切分：

```bash
split -b 100m kylin-screen-switch-offline-final.tar.gz \
      kylin-screen-switch-offline-final.tar.gz.part
```

接收端合并与校验：

```bash
cat kylin-screen-switch-offline-final.tar.gz.part* > kylin-screen-switch-offline-final.tar.gz
sha256sum -c kylin-screen-switch-offline-final.tar.gz.part001.sha256
tar xzf kylin-screen-switch-offline-final.tar.gz
```
