# 撤销「窗口收回主屏」—— 增量包

配套已装好的「关副屏后窗口自动回主屏」方案。之前只有单向的「收回」，窗口挤到主屏后就回不去了；`dual.sh` 只恢复屏幕输出、不还原窗口位置。本包补上成对的**撤销**。

**不含 deb、不改已有脚本之外的任何东西、不用重配已有快捷键、不用注销重登、不用重启守护。**

## 安装（3 条命令）

把 `kylin-screen-undo.tar.gz.part001` 传到麒麟机器：

```bash
cat kylin-screen-undo.tar.gz.part001 > kylin-screen-undo.tar.gz
tar xzf kylin-screen-undo.tar.gz
cd kylin-screen-undo && bash install.sh
```

## 用法

| 动作 | 桌面图标 | 快捷键入口 | 建议按键 |
|---|---|---|---|
| 收回（已有） | 关闭副屏（窗口自动回主屏） | `kylin-screen-single.desktop` | `Ctrl+Alt+Down` |
| **撤销（本包新增）** | **撤销收回窗口** | **`kylin-screen-restore.desktop`** | **`Ctrl+Alt+Z`** |
| 只恢复双屏（已有，不动窗口） | — | `kylin-screen-dual.desktop` | `Ctrl+Alt+Up` |
| 急救收回（已有） | — | `kylin-screen-gather.desktop` | `Ctrl+Alt+G` |

桌面图标双击即可用；若麒麟提示未信任，右键选「允许启动 / 信任」。快捷键到 **系统设置 → 设备/键盘 → 快捷键 → 自定义快捷键 → 添加**，「程序」栏点「选择」选 `.desktop`，「按键」栏**实际按下**组合键。

## 撤销做了什么

1. 若副屏输出还没启用，先调用 `dual.sh` 恢复双屏（否则窗口搬回副屏坐标仍不可见）；
2. 按快照把每个窗口放回**原来的屏幕、坐标和尺寸**；
3. 原本最大化的窗口重新最大化；已经关掉的窗口自动跳过；
4. 光标不动，仍留在你正在用的屏幕上。

## 快照机制（避免被错误状态覆盖）

- 执行「收回」（`single.sh` / `gather.sh` / 急救键 / 守护触发）**移动窗口之前**，`snapshot.sh` 会记录所有窗口的 `id desktop x y w h 最大化状态`，写到 `~/.cache/kylin-screen-switch/window-layout.snapshot`；
- 只在**当前是多屏**且**确实有窗口位于主屏之外**时才写，因此重复按「关闭副屏」、或守护在单屏状态下触发，都不会用「窗口已全挤在主屏」的状态覆盖掉有效快照；
- `--dry-run` / `--check`（安装自检、守护高频巡检）**不写快照**；
- 快照保留，撤销可重复执行；下一次「收回」会写入新快照覆盖。

## 常见问题

| 现象 | 说明 |
|---|---|
| 提示「没有可撤销的窗口快照」 | 还没执行过收回，或快照文件被清理过。此时只恢复双屏，不动窗口 |
| 撤销后某些窗口没回副屏 | 该窗口在收回后被关掉了，自动跳过；或它原本就在主屏，本来就不用还原 |
| 撤销后窗口位置和你手动重排的不一样 | 撤销按「最近一次收回时」的布局还原，人工重排请直接拖动 |
| 想看每次还原了哪些窗口 | `~/.cache/kylin-screen-switch/gather.log` 里的 `restore 0x... -> (x,y,w,h)` |

## 包内文件

`install.sh`、`gather.sh`（增加快照调用）、`snapshot.sh`、`restore.sh`、`README.md`、`SHA256SUMS`。
