# 构建 Better Multiplayer 好友版

使用 Windows x64、PowerShell 7、Windows 的 .NET Framework 4.x C# 编译器，以及 [Zig 0.15.2](https://ziglang.org/download/#release-0.15.2)。

在仓库根目录用 PowerShell 7 执行，按本机位置填写 `zig.exe` 路径。

```powershell
.\Build-FriendsSetup.ps1 -ZigPath 'C:\Tools\zig-x86_64-windows-0.15.2\zig.exe'
```

构建脚本会编译联机 DLL、Mod 同步助手和安装器，并将组件打进安装 EXE。安装 EXE 与好友版 ZIP 都生成在 `dist/Friends-Only/`。编译使用本仓库的源码和上述工具。安装及运行使用玩家本机的 Steam 游戏。

忏悔龙独立插件使用 `.\Build.ps1 -Repentogon` 构建，插件包位于 `dist/REPENTOGON/`。

## 回归测试

在仓库根目录运行房间版本匹配、设备断连、窗口切换、失步恢复和联机输入测试。

```powershell
$zig = 'C:\Tools\zig-x86_64-windows-0.15.2\zig.exe'
& $zig cc -target x86-windows-gnu -std=gnu23 -O2 -Wall -Wextra -Werror tests/stability.c -o "$env:TEMP\bm-stability.exe"
if ($LASTEXITCODE -eq 0) { & "$env:TEMP\bm-stability.exe" }
& $zig cc -target x86-windows-gnu -std=gnu23 -O2 -Wall -Wextra -Werror tests/lobby-builds.c -o "$env:TEMP\bm-lobby-builds.exe"
if ($LASTEXITCODE -eq 0) { & "$env:TEMP\bm-lobby-builds.exe" }
& $zig cc -target x86-windows-gnu -std=gnu23 -O2 -Wall -Wextra -Werror tests/repentogon.c -o "$env:TEMP\bm-repentogon.exe"
if ($LASTEXITCODE -eq 0) { & "$env:TEMP\bm-repentogon.exe" }
```

在仓库根目录运行 `lua tests/minimap.lua` 可验证地图键、显示模式和快传权限。测试使用 Lua 5.3。

在仓库根目录运行 `lua tests/workshop.lua` 可验证中英文版本提醒和 F8 切换。

运行 `.\tests\workshop-package.ps1 -Package <工坊包目录> -PreviousHelper <上一版同步助手路径>` 可验证新旧客户端读取工坊包、XML 编码兼容和 Mod 扫描。

运行 `lua tests/repentogon-guard.lua` 可验证忏悔龙联机的随机序列、调试界面和退房恢复。用 Zig 构建 `tests/repentogon-guard.c` 后，传入 REPENTOGON 1.1.3a 目录可验证配套 Lua 运行库和插件接口。

在仓库根目录运行以下命令可验证联机菜单防护、挑战 45 日志、同步计划和确认弹窗。

```powershell
lua tests/config-menu.lua
lua tests/challenge45.lua
.\tests\sync-plan.ps1
& $zig cc -target x86-windows-gnu -std=gnu23 -O2 -Wall -Wextra -Werror tests/sync-popup.c -o "$env:TEMP\bm-popup.exe"
if ($LASTEXITCODE -eq 0) { & "$env:TEMP\bm-popup.exe" }
```

## 发布

0.6.1 的安装版和便携版位于 `dist/Friends-Only/`。GitHub Release 使用标签 `v0.6.1`，工坊版将同一份安装程序打包到 `installer.zip`，同时提供忏悔龙独立插件包。
