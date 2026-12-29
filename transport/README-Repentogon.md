# Better Multiplayer 0.6.1 · 忏悔龙好友联机

适用 Windows Steam 版 REPENTOGON 1.1.3a（J273）。

1. 双方先用 REPENTOGON Launcher 完成忏悔龙安装。若原来的联机安装版已接管 Steam 启动入口，可先运行游戏目录中的 `BetterMultiplayer-Uninstall.exe` 恢复入口。
2. 退出游戏，将压缩包里的 `Repentogon` 文件夹解压到以撒游戏目录。确认 `zhlBetterMultiplayer.dll` 和 `zhlLoader.dll` 在同一目录。
3. 双方从 REPENTOGON Launcher 启动忏悔龙，进入 **Multiplayer → Friend Match**，通过 Steam 邀请好友。

请房主和客机一起安装 0.6.1 插件。开局前会核对已加载的 Mod、版本和顺序。出现差异时，按房主的列表调整后重新进房。普通版和忏悔龙版混用时，0.6.1 客户端会提示版本差异。

好友房里，游戏和界面分开抽取随机数。调试面板、技能树编辑和 Just Gambling 手动抽奖暂时关闭，Flip 触发的抽奖直接发奖。脚本可调用 `help` 和 `reloadshaders`。退房后恢复单机操作。

联机日志在 `Repentogon/bettermultiplayer-rgon.log`。退出游戏后，移出 `zhlBetterMultiplayer.dll` 即可恢复忏悔龙默认菜单。
