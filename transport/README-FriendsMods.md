# Better Multiplayer 0.6.1 好友 Mod 联机

支持 Windows Steam 版 Repentance+ 1.9.7.19.J511、1.9.7.20.J514、1.9.7.21.J522 和 1.9.7.22.J527。房间成员须使用相同的游戏版本和联机客户端。

## 启动

便携版解压后运行 `Start-FriendsMods.cmd`。加入忏悔龙好友房时，请双方使用忏悔龙专用插件并从 REPENTOGON Launcher 启动。

双方运行同一版安装 EXE 并选择游戏目录。之后从 Steam 点击「开始游戏」即可启动 Better Multiplayer，窗口标题会显示 **(better multiplayer)**。

安装 EXE 和 Steam 启动入口会直接准备联机副本并启动游戏。

若 Steam 更新后恢复了原版启动入口，运行新版 Better Multiplayer 安装器即可重新接入。

可以建立公开房，也可以继续通过 Steam 好友邀请联机。公开房列表显示版本相同、可加入且还有空位的 Better Multiplayer 房间。

手动指定游戏目录时，在解压目录运行以下命令。

```powershell
.\Install.ps1 -GameDirectory 'D:\SteamLibrary\steamapps\common\The Binding of Isaac Rebirth' -FriendsOnly
```

## 中文补丁

好友版沿用游戏本身的语言与联机页面文案。需要《忏悔+》中文时，可单独安装与游戏版本匹配的汉化补丁。

已经装好与游戏版本匹配的中文补丁的玩家可以直接运行好友版安装器。安装器会保留打过汉化的游戏本体，并让联机副本继续使用现有的 `bootstp.dll`。

好友版安装器会在游戏目录放置 `cn_check_bypass.it`，内容为 `Better Multiplayer`，供支持该标记的中文补丁识别。先装好友版再装汉化时，在汉化安装器里选择游戏目录的 `isaac-ng.bettermultiplayer-original.exe`。下次启动好友版时会自动更新联机副本。

## 失步恢复

所有成员使用本次发布的同一版安装包。失步后，房主在原对局继续，客机确认加入提示，也可从 **Friend Match** 重回房间。Mod 和角色列表核对完成后，房主清房并稍候，或进入下一层，即可同步检查点。

## Mod 同步

房主在建房前选好 Mod 和配置。Mod Config Menu 可在单机中使用，联机期间菜单保持关闭。配置相同时直接进房。需要同步时，弹窗会显示 Mod 开关、启用列表、设置、缓存安装或工坊下载等变更。确认后客户端会检查工坊版本和配置，重启并尝试回到原房。选择取消可留在游戏，离开房间后可重新尝试。扫描出错或同步超时时，窗口标题会提示原因，处理后重新进房即可。两种房间都会对齐启用列表、Mod Config Menu 中文版的设置，以及 Mod 数据目录里的 config.json、settings.json 和 options.json。私人制作的本地 Mod 由各位玩家提前安装。

TimeMachine [Fixed] 与 Range fix for Bones & Sword 会同步三个存档槽中的配置。Mod Config Menu 中文版会保留各自的对局数据。同步前的本地配置保存在游戏目录的 `BetterMultiplayerBackups` 中。

启用角色 Mod 后，继续在好友房选角菜单向左或右切换即可找到自定义角色，普通和里角色沿用原菜单切换键。好友房沿用单人角色的肖像资源。开局前会核对双方加载的角色列表。

## GoodTrip 与 GoodTripPlus

房主启用 GoodTripPlus 时，建房会检查 MiniMAPI（1978904635）。出现依赖提示时选择继续，客户端会启用或安装 MiniMAPI。重启后请重新建房。客机按同步提示加入，双方各自保留地图存档。

启用 MiniMAPI 后，每位玩家都可短按地图键切换显示模式，长按展开地图。房主用按住地图键的设备控制内置快传或 GoodTripPlus 的选房光标，全队同步传送。单人模式沿用原有地图设置。

## TimeMachine、共享随机数与内置防失步

联机支持 **TimeMachine** 和 **TimeMachine [Fixed]**。同时启用时优先使用 Fixed。联机时原版机器和永恒宝箱可加速，其他 Mod 添加的机器按正常速度运行。内置防失步功能会处理联机随机数、方向输入、跟班及属性缓存。

房主按 F10 或反引号键打开联机控制台。输入 `giveitem c1` 为首位玩家添加道具，输入 `removeitem c1` 移除道具。编号范围为 `c1` 到 `c732`。

其他 Mod 也可以在同步的游戏更新回调中使用 `BetterMultiplayerRng.Float(stream, entitySeed, actorSeed, sample)` 或 `IsaacOnlineDesyncGuard.API`。

## 卸载

退出游戏，双击游戏目录中的 **BetterMultiplayer-Uninstall.exe** 并确认。Steam 恢复启动原版游戏。

联机记录位于 `%LOCALAPPDATA%\BetterMultiplayer\Friends-Mods` 中对应安装目录的 `Native-P2P\J527-Friends\transport.log`。其他版本使用对应的 J522、J514 或 J511 目录。

联机挑战 45 时，在游戏存档目录的 `log.txt` 搜索 `[BM challenge45]` 可查看抽取和基座生成时的道具编号、房间种子和事件种子。
