# Better Multiplayer 0.5.0 好友 Mod 预览版

支持 Windows Steam 版 Repentance+ 1.9.7.19.J511 和 1.9.7.20.J514。房间成员须使用相同的游戏版本和联机客户端。

## 启动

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

双方用同一版好友包启动。失步后，房主在原对局继续，客机确认游戏显示的加入提示，也可从 **Friend Match** 重新加入房主。客机回房后，房主清完当前房间即可同步房主的房间检查点，一起继续这一局。下楼时也会同步楼层检查点。

## Mod 同步

房主在建房前选好 Mod 和配置。客机需要同步时，会先看到游戏内弹窗，列出待下载的工坊 Mod。选择继续后，Steam 会准备所需 Mod，客机会重启并尝试回到原房。选择取消可留在游戏，离开房间后可重新尝试。两种房间都会对齐启用列表、Mod Config Menu 中文版的设置，以及 Mod 数据目录里的 config.json、settings.json 和 options.json。私人制作的本地 Mod 由各位玩家提前安装。

启动器和 Mod 同步组件无需读取或写入 `options.ini`。联机副本在游戏进程内选择 Steam 联机模式，同步重启时在本次游戏进程内采用房主的 Mod 总开关。游戏保存设置时会保留玩家原来的值。

启用角色 Mod 后，继续在好友房选角菜单向左或右切换即可找到自定义角色，普通和里角色沿用原菜单切换键。好友房沿用单人角色的肖像资源。开局前会核对双方加载的角色列表。

## GoodTrip 与 GoodTripPlus

好友版推荐搭配工坊 **GoodTripPlus**（`3813175350`，需启用 MiniMAPI `1978904635`）。启用 GoodTripPlus 时，好友版会自动接管其联机传送并同步到全队，无需额外配置。

未安装 GoodTripPlus 时，好友版会自动启用内置快传作为回退（已修复大房间下鼠标坐标偏移与点击失效问题）。好友版会跳过旧版 `GoodTrip`（`1630477831`）以免冲突。

## TimeMachine、共享随机数与内置防失步（DesyncGuard）

好友联机同时支持原版 **TimeMachine**（`2617557401`）和 **TimeMachine [Fixed]**（`3169946719`），并同步相关配置。

联机模拟期间会自动提供全局确定性 `math.random`、`Random()`、`RandomVector()` 与本地输入/控制台隔离，并内置防失步守卫（参考 `IsaacOnlineDesyncGuard`，对高危跟班如水蛭、长腿蛛、沙袋、Spider Mod、三四级肉哥/绷带妹、血狗以及 R 键/亮暗灯泡/里以撒被动道具切换等自动稳定与重算属性缓存，同时自动跳过独立版 `3760197742` 避免与 TimeMachine 冲突）。

其他 Mod 也可以在同步的游戏更新回调中使用 `BetterMultiplayerRng.Float(stream, entitySeed, actorSeed, sample)` 或 `IsaacOnlineDesyncGuard.API`。

## 卸载

退出游戏，双击游戏目录中的 **BetterMultiplayer-Uninstall.exe** 并确认。Steam 恢复启动原版游戏。

联机记录位于 `%LOCALAPPDATA%\BetterMultiplayer\Friends-Mods` 下对应安装目录的 `Native-P2P\J514-Friends\transport.log` 或 `Native-P2P\J511-Friends\transport.log`。
