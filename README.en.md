# Better Multiplayer 0.6.2

[简体中文](README.md) · English

[Windows installer](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-Friends-Mods-Setup.exe) · [Portable ZIP](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-Friends-Mods.zip) · [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3844818566&l=english)

The host and all guests should install **0.6.2** and use the same game version. Supports The Binding of Isaac: Repentance+ for Windows on Steam, builds 1.9.7.19.J511, 1.9.7.20.J514, 1.9.7.21.J522 and 1.9.7.22.J527.

## Install and play

For REPENTOGON 1.1.3a (J273), both players should extract the [standalone plugin](https://github.com/acetyline/-issac-better-multiplayer/releases/download/v0.6.2/BetterMultiplayer-0.6.2-REPENTOGON-1.1.3a.zip) to the game folder and use the REPENTOGON Launcher. The same archive is in the Workshop folder.

Standard installation

1. Close the game, run the installer, and select the game folder. For the Workshop version, extract `installer.zip` from the mod folder first.
2. Launch through Steam and open **Multiplayer → Friend Match** to invite friends or join a public lobby.
3. Review the changes when joining. After a restart, the client will try to rejoin the lobby.

Enable the [Workshop companion](https://steamcommunity.com/sharedfiles/filedetails/?id=3844818566&l=english) to check your client version at the start of a run. If the Workshop has a newer version, press **F8** to hide or reopen the reminder.

## Main features

- **Mod sync** · Match the host's enabled mods and supported settings while keeping your own Chinese patches and supported cosmetic mods.
- **Maps and fast travel** · With MiniMAPI, tap the map key to cycle views or hold to expand. The host can move the team with GoodTripPlus or the built-in GoodTrip.
- **Desync recovery** · After a DESYNC warning, guests can rejoin and try to resume from a checkpoint when the host clears a room or enters the next floor.
- **Machine speedups** · TimeMachine and TimeMachine [Fixed] speed up vanilla machines and Eternal Chests.
- **Host console** · Press **F10** as the host and use `giveitem c1` or `removeitem c1` to give or remove an item for player one.

To restore the original launcher, close the game and run `BetterMultiplayer-Uninstall.exe` in the game folder.

[Player guide in Chinese](transport/README-FriendsMods.md) · [Build guide in Chinese](BUILD.md) · [Original GoodTrip](https://steamcommunity.com/sharedfiles/filedetails/?id=1630477831) · Feedback via QQ group 1137540529

## Changes in 0.6.2

- 修复了东方和忏悔龙的一些bug

## Changes in 0.6.1

- 修复bug

## Changes in 0.6

- 尝试适配了忏悔龙

## Changes in 0.5.7

- Fixed a desync that could occur when opening Mod Config Menu in online co-op.

## Changes in 0.5.6

- Added support for Repentance+ 1.9.7.22.J527.

## Changes in 0.5.5

- Added support for Repentance+ 1.9.7.21.J522.
- Fixed other players’ movement interfering with the host’s fast travel cursor.
- Fixed empty download lists and repeated restart prompts during mod sync.
- Fixed mod sync when MiniMAPI is partially installed.
- Challenge 45 logs item rolls and pedestal spawns under `[BM challenge45]` in `log.txt`.

## Changes from 0.4.0 to 0.5.4

### Features and improvements

- The Workshop mod checks for client updates when a run starts. Press F8 to toggle the reminder.
- Added built-in desync protection for co-op.
- Added team fast travel with GoodTripPlus.
- Each player can control their own MiniMAPI view.
- Hosts can install, enable, or repair MiniMAPI when creating a lobby.
- Added co-op support for TimeMachine [Fixed].
- Added a host console for giving and removing items.
- More mods now sync settings across save slots.
- Players can keep their own Chinese patches and supported cosmetic mods.
- Improved compatibility with Touhou Reverie and T.K.C.G. (Zhen Zhen Ri Shang).

### Fixes

- Fixed the map and fast travel failing to open for some co-op hosts.
- Reduced the risk of crashes during long sessions.
- Reduced the risk of crashes and desyncs when opening the map.
- Fixed the map key failing to respond for guests.
- Fixed inaccurate room selection with the mouse and controller.
- Fixed stale map cursors after pausing or changing rooms.
- Fixed crashes that could occur when speeding up machines.
- Fixed co-op compatibility issues with Spirit Sword and the bone club.
- Fixed crashes when disconnecting a controller or switching windows.
- Fixed some players being unable to join public lobbies hosted by non-friends.
- Fixed the game closing after mod scan errors or sync timeouts.
- Improved rejoining and run recovery after a desync.
