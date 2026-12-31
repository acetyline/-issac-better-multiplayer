# Better Multiplayer 0.6.2

简体中文 · [English](README.en.md)

[安装版 EXE](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-Friends-Mods-Setup.exe) · [便携版 ZIP](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-Friends-Mods.zip) · [Steam 创意工坊](https://steamcommunity.com/sharedfiles/filedetails/?id=3844818566&l=schinese)

房主和客机请一起升级到 **0.6.2**，并使用相同的游戏版本。支持 Windows Steam 版《以撒的结合：忏悔+》1.9.7.19.J511、1.9.7.20.J514、1.9.7.21.J522 和 1.9.7.22.J527。

## 安装与联机

使用忏悔龙 1.1.3a（J273）时，双方请下载[忏悔龙独立插件](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-REPENTOGON-1.1.3a.zip)，按[插件安装说明](transport/README-Repentogon.md)操作。工坊目录中也有同名压缩包。

普通版安装步骤

1. 退出游戏，运行安装版 EXE 并选择游戏目录。使用工坊版时，先解压 Mod 目录中的 `installer.zip`。
2. 从 Steam 启动游戏，进入 **Multiplayer → Friend Match**，邀请好友或加入公开房。
3. 进房后确认需要同步的内容。重启后客户端会尝试自动回房。

启用[工坊配套 Mod](https://steamcommunity.com/sharedfiles/filedetails/?id=3844818566&l=schinese) 后，开局时会检查客户端版本。工坊有新版时会显示提醒，按 **F8** 可隐藏或重新显示。

## 主要功能

- **Mod 同步** · 跟随房主同步启用列表和常用配置，各自保留汉化补丁和部分外观 Mod。
- **地图与快传** · 启用 MiniMAPI 后，短按地图键切换显示模式，长按展开地图。房主可用 GoodTripPlus 或内置 GoodTrip 带全队快传。
- **失步恢复** · 出现 DESYNC 后，客机可重新进房，等房主清房或下楼后尝试从检查点续局。
- **机器加速** · 支持 TimeMachine 和 TimeMachine [Fixed]，可加速原版机器和永恒宝箱。
- **房主控制台** · 按 **F10** 打开，输入 `giveitem c1` 或 `removeitem c1` 给首位玩家添加或移除道具。

退出游戏后，运行游戏目录中的 `BetterMultiplayer-Uninstall.exe` 可恢复原版启动入口。

[好友版说明](transport/README-FriendsMods.md) · [构建说明](BUILD.md) · [GoodTrip 原作](https://steamcommunity.com/sharedfiles/filedetails/?id=1630477831) · 反馈 QQ 群 1137540529

## 0.6.2 更新日志

- 修复了东方和忏悔龙的一些bug

## 0.6.1 更新日志

- 修复bug

## 0.6 更新日志

- 尝试适配了忏悔龙

## 0.5.7 更新日志

- 修复联机时打开 Mod Config Menu 可能导致的失步。

## 0.5.6 更新日志

- 适配《忏悔+》1.9.7.22.J527。

## 0.5.5 更新日志

- 适配《忏悔+》1.9.7.21.J522。
- 修复其他玩家移动干扰房主快传选房的问题。
- 修复 Mod 同步时下载列表为空和重复提示重启的问题。
- 修复 MiniMAPI 安装残缺时的同步问题。
- 联机挑战 45 的道具抽取和基座记录可在 `log.txt` 中搜索 `[BM challenge45]`。

## 0.5.4 更新日志（相比 0.4.0）

### 新增与改进

- 启用工坊 Mod 后，开局时自动提醒更新客户端，按 F8 可隐藏或重新显示。
- 新增内置防失步功能，改善多人联机稳定性。
- 支持 GoodTripPlus 联机快传。
- 支持每位玩家独立操作 MiniMAPI 地图。
- 建房时可按提示安装、启用或修复 MiniMAPI。
- 支持 TimeMachine [Fixed] 联机加速。
- 新增房主道具控制台。
- 支持同步更多 Mod 的多存档配置。
- 支持玩家各自保留汉化补丁和部分外观 Mod。
- 改善东方 Reverie、蒸蒸日上等大型 Mod 的兼容性。

### 问题修复

- 修复部分联机房主的地图键和快传功能失效的问题。
- 降低长时间联机时的闪退风险。
- 降低开地图时的闪退和失步风险。
- 修复客机地图键失效的问题。
- 修复鼠标选房偏移和手柄选房异常。
- 修复暂停或换房后地图光标残留的问题。
- 修复机器加速时可能发生的闪退。
- 修复灵剑和骨棒的部分联机兼容问题。
- 修复手柄断开或切换窗口时可能发生的闪退。
- 修复部分玩家加入非好友公开房失败的问题。
- 修复 Mod 扫描出错或同步超时后游戏自动退出的问题。
- 改善失步后重新进房和恢复对局的稳定性。
