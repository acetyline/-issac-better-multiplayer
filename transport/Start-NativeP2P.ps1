param(
    [string] $GameDirectory,
    [ValidateSet('Prepare', 'Verify', 'Launch')]
    [string] $Action = 'Launch',
    [string] $TransportDll,
    [string] $InstallRoot,
    [string] $OriginalExecutable,
    [int] $SteamEntryProcessId,
    [string] $EncodedGameArguments,
    [switch] $FriendsOnly
)

$ErrorActionPreference = 'Stop'
if ($InstallRoot) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    foreach ($module in 'Microsoft.PowerShell.Management', 'Microsoft.PowerShell.Utility') {
        Import-Module -Name (Join-Path $PSHOME "Modules/$module/$module.psd1")
    }
}
$package = Split-Path -Parent $PSScriptRoot
$buildPath = if ($FriendsOnly) { 'dist/Friends-Only/Native-P2P' } else { 'dist/Native-P2P' }
$buildPackage = Join-Path $package $buildPath
if (!$GameDirectory) {
    foreach ($location in $package, $buildPackage) {
        $configuration = Join-Path $location 'game-path.txt'
        if (Test-Path -LiteralPath $configuration -PathType Leaf) {
            $GameDirectory = [IO.File]::ReadAllText($configuration).Trim()
            if ($GameDirectory) { break }
        }
    }
    if (!$GameDirectory) {
        $steamPath = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
        if (!$steamPath -and ${env:ProgramFiles(x86)}) { $steamPath = Join-Path ${env:ProgramFiles(x86)} 'Steam' }
        if ($steamPath) {
            $libraries = @($steamPath)
            $folderList = Join-Path $steamPath 'steamapps/libraryfolders.vdf'
            if (Test-Path -LiteralPath $folderList -PathType Leaf) {
                foreach ($entry in [regex]::Matches([IO.File]::ReadAllText($folderList), '(?im)^\s*"path"\s*"([^"]+)"')) {
                    $libraries += $entry.Groups[1].Value.Replace('\\', '\')
                }
            }
            foreach ($library in $libraries) {
                $apps = Join-Path $library 'steamapps'
                $candidate = Join-Path $apps 'common/The Binding of Isaac Rebirth'
                if ((Test-Path -LiteralPath (Join-Path $apps 'appmanifest_250900.acf') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path $candidate 'isaac-ng.exe') -PathType Leaf)) {
                    $GameDirectory = $candidate
                    break
                }
            }
        }
    }
    if (!$GameDirectory) { throw '请用 Install.ps1 指定游戏安装目录。' }
}
if (!$TransportDll) {
    $TransportDll = Join-Path $PSScriptRoot 'bm_steam.dll'
    if (!(Test-Path -LiteralPath $TransportDll -PathType Leaf)) {
        $TransportDll = Join-Path $buildPackage 'transport/bm_steam.dll'
    }
}
$game = [IO.Path]::GetFullPath($GameDirectory)
$stock = if ($OriginalExecutable) { [IO.Path]::GetFullPath($OriginalExecutable) } else { Join-Path $game 'isaac-ng.exe' }
if (!$OriginalExecutable -and $FriendsOnly -and [IO.File]::Exists($stock)) {
    $entry = try { [Reflection.AssemblyName]::GetAssemblyName($stock).Name } catch [BadImageFormatException] { $null }
    if ($entry -in 'BetterMultiplayer-0.6.2-Friends-Mods-Setup', 'BetterMultiplayer-0.6.1-Friends-Mods-Setup', 'BetterMultiplayer-0.6-Friends-Mods-Setup', 'BetterMultiplayer-0.5.7-Friends-Mods-Setup', 'BetterMultiplayer-0.5.6-Friends-Mods-Setup', 'BetterMultiplayer-0.5.5-Friends-Mods-Setup', 'BetterMultiplayer-0.5.4-Friends-Mods-Setup', 'BetterMultiplayer-0.5.3-Friends-Mods-Setup', 'BetterMultiplayer-0.5.2-Friends-Mods-Setup', 'BetterMultiplayer-0.5.1-Friends-Mods-Setup', 'BetterMultiplayer-0.5.0-Friends-Mods-Setup', 'BetterMultiplayer-0.4.0-Friends-Mods-Setup', 'BetterMultiplayer-0.3.0-preview-J511-Friends-Mods-Setup') {
        $stock = Join-Path $game 'isaac-ng.bettermultiplayer-original.exe'
    }
}
$steam = Join-Path $game 'steam_api.dll'
$ascii = [Text.Encoding]::ASCII
$bytes = [IO.File]::ReadAllBytes($stock)
$steamBytes = [IO.File]::ReadAllBytes($steam)
$stockImports = @(
    'SteamAPI_GetHSteamUser', 'SteamAPI_RegisterCallback', 'SteamAPI_RegisterCallResult',
    'SteamAPI_RunCallbacks', 'SteamAPI_Shutdown', 'SteamAPI_UnregisterCallback', 'SteamAPI_UnregisterCallResult',
    'SteamInternal_ContextInit', 'SteamInternal_FindOrCreateUserInterface', 'SteamInternal_SteamAPI_Init'
)

function Get-Offset {
    param([uint32] $Rva)
    for ($i = 0; $i -lt $sectionCount; $i++) {
        $section = $sections + 40 * $i
        $address = [BitConverter]::ToUInt32($bytes, $section + 12)
        $size = [BitConverter]::ToUInt32($bytes, $section + 16)
        if ($Rva -ge $address -and ($Rva - $address) -lt $size) {
            return [int]([BitConverter]::ToUInt32($bytes, $section + 20) + $Rva - $address)
        }
    }
    throw "请核对 Repentance+ $gameBuild 安装文件。"
}

function Get-Name {
    param([int] $Offset)
    $end = [Array]::IndexOf($bytes, [byte]0, $Offset)
    if ($end -lt $Offset -or $end - $Offset -gt 128) { throw '请核对游戏导入表。' }
    return $ascii.GetString($bytes, $Offset, $end - $Offset)
}

function Set-GameInstruction {
    param([uint32] $Rva, [byte[]] $Expected, [byte[]] $Replacement)
    $offset = Get-Offset $Rva
    for ($i = 0; $i -lt $Expected.Length; $i++) {
        if ($bytes[$offset + $i] -ne $Expected[$i]) {
            throw "请通过 Steam 验证 Repentance+ $gameBuild 的安装文件。"
        }
    }
    $Replacement.CopyTo($bytes, $offset)
}

function Test-BinaryVersion {
    param([byte[]] $Image, [int] $Length, [int] $Header, [uint32] $Timestamp)
    return $Image.Length -eq $Length -and
        [BitConverter]::ToUInt16($Image, 0) -eq 0x5A4D -and
        [BitConverter]::ToInt32($Image, 0x3c) -eq $Header -and
        [BitConverter]::ToUInt32($Image, $Header) -eq 0x4550 -and
        [BitConverter]::ToUInt16($Image, $Header + 4) -eq 0x14c -and
        [BitConverter]::ToUInt16($Image, $Header + 24) -eq 0x10b -and
        [BitConverter]::ToUInt32($Image, $Header + 8) -eq $Timestamp
}

if (!('BetterMultiplayer.FileBytes' -as [type])) {
    Add-Type -TypeDefinition @'
using System.IO;

namespace BetterMultiplayer
{
    public static class FileBytes
    {
        public static bool Matches(string path, byte[] expected)
        {
            if (!File.Exists(path))
                return false;

            byte[] actual = File.ReadAllBytes(path);
            if (actual.Length != expected.Length)
                return false;

            for (int offset = 0; offset < expected.Length; offset++)
            {
                if (actual[offset] != expected[offset])
                    return false;
            }
            return true;
        }
    }
}
'@
}

function Invoke-ModSync {
    param([string] $Operation, [string] $Session, [string] $ModsEnabled = '')
    $arguments = foreach ($value in $Operation, $game, $Session, $ModsEnabled) {
        $trailing = $value.Length - $value.TrimEnd('\').Length
        '"' + $value + ('\' * $trailing) + '"'
    }
    $command = [Diagnostics.ProcessStartInfo]::new($syncHelper, ($arguments -join ' '))
    $command.UseShellExecute = $false
    $command.CreateNoWindow = $true
    $command.RedirectStandardOutput = $true
    $command.RedirectStandardError = $true
    $command.StandardOutputEncoding = [Text.Encoding]::UTF8
    $command.StandardErrorEncoding = [Text.Encoding]::UTF8
    $helper = [Diagnostics.Process]::Start($command)
    try {
        $result = $helper.StandardOutput.ReadToEndAsync()
        $problem = $helper.StandardError.ReadToEnd().Trim()
        $helper.WaitForExit()
        if ($helper.ExitCode -ne 0) {
            if (!$problem) { $problem = 'Mod 同步组件提前退出。' }
            throw $problem
        }
        if ($Operation -eq 'plan' -and $result.Result.Trim()) {
            Write-LaunchLog ($result.Result.Trim())
        }
        if ($Operation -eq 'apply') {
            $enabled = $result.Result.Trim()
            if ($enabled -notmatch '^[01]$') { throw 'Mod 同步组件未返回有效的 Mod 开关。' }
            return $enabled
        }
    } finally { $helper.Dispose() }
}

function Write-LaunchLog {
    param([string] $Message)
    $timestamp = [DateTimeOffset]::Now.ToString('yyyy-MM-dd HH:mm:ss.fff zzz')
    try {
        [IO.File]::AppendAllText($transportLog, "$timestamp [launcher] $Message`r`n")
    }
    catch [IO.IOException] { Write-Verbose $_.Exception.Message }
    catch [UnauthorizedAccessException] { Write-Verbose $_.Exception.Message }
}

function Wait-ModSyncGame {
    param([Diagnostics.Process] $Process, [string] $Session)
    $scanned = ''
    $completed = @{ plan = ''; check = '' }
    $apply = Join-Path $Session 'apply.txt'
    $scan = Join-Path $Session 'scan.txt'
    $errorFile = Join-Path $Session 'error.txt'
    $nextClose = [DateTime]::MinValue
    $problem = ''
    $route = ''
    while (!$Process.WaitForExit(300)) {
        if (Test-Path -LiteralPath $errorFile -PathType Leaf) {
            $issue = [IO.File]::ReadAllText($errorFile).Trim()
            if ($issue -and $issue -ne $problem) { Write-LaunchLog "Mod sync error $issue" }
            $problem = $issue
        }
        if (!$route -and (Test-Path -LiteralPath $scan -PathType Leaf)) {
            $request = [IO.File]::ReadAllText($scan).Trim()
            if ($request -match '^[0-9]{1,20} ([01]) [0-9]{1,20}$' -and $request -ne $scanned) {
                $result = $request
                try { Invoke-ModSync -Operation scan -Session $Session -ModsEnabled $Matches[1] }
                catch {
                    Write-LaunchLog $_.Exception.Message
                    $result = '!' + $request
                }
                [IO.File]::WriteAllText((Join-Path $Session 'scan-ready.txt'), $result)
                $scanned = $request
            }
        }
        if (!$route -and $scanned) {
            foreach ($operation in 'plan', 'check') {
                if ($completed[$operation] -eq $scanned) { continue }
                $file = Join-Path $Session "$operation.txt"
                if (!(Test-Path -LiteralPath $file -PathType Leaf)) { continue }
                if ([IO.File]::ReadAllText($file).Trim() -ne $scanned) { continue }
                try { Invoke-ModSync -Operation $operation -Session $Session -ModsEnabled $scanned }
                catch {
                    Write-LaunchLog $_.Exception.Message
                    [IO.File]::WriteAllText((Join-Path $Session "$operation-ready.txt"), '!' + $scanned)
                }
                $completed[$operation] = $scanned
            }
        }
        if (!$route -and (Test-Path -LiteralPath $apply -PathType Leaf)) {
            $request = [IO.File]::ReadAllText($apply).Trim()
            if ($request -match '^[0-9]{1,20} [0-9]{1,20}$') { $route = $request }
        }
        if ($route -and [DateTime]::UtcNow -ge $nextClose) {
            if ($nextClose -eq [DateTime]::MinValue) {
                Write-LaunchLog "Closing game process $($Process.Id) for Mod synchronization."
            }
            $Process.Refresh()
            try { [void]$Process.CloseMainWindow() }
            catch [InvalidOperationException] { if (!$Process.HasExited) { throw } }
            $nextClose = [DateTime]::UtcNow.AddSeconds(3)
        }
    }
    Write-LaunchLog "Game process $($Process.Id) exited with code $($Process.ExitCode)."
    if (!$route -and (Test-Path -LiteralPath $apply -PathType Leaf)) {
        $request = [IO.File]::ReadAllText($apply).Trim()
        if ($request -match '^[0-9]{1,20} [0-9]{1,20}$') { $route = $request }
    }
    return $route
}

$isJ514 = Test-BinaryVersion $bytes 9539592 0x140 0x6B0775BF
$isJ522 = Test-BinaryVersion $bytes 9581064 0x148 0x6B2C6AB9
$isJ527 = Test-BinaryVersion $bytes 9581064 0x148 0x6B2E00D5
if ((!$isJ527 -and !$isJ522 -and !$isJ514 -and !(Test-BinaryVersion $bytes 9537032 0x140 0x6B01D5E1)) -or
    !(Test-BinaryVersion $steamBytes 266336 0x108 0x672A8EF8)) {
    throw '当前启动配置适用于 Windows Steam 版 Repentance+ 1.9.7.19.J511、1.9.7.20.J514、1.9.7.21.J522 和 1.9.7.22.J527。'
}
$gameBuild = if ($isJ527) { 'J527' } elseif ($isJ522) { 'J522' } elseif ($isJ514) { 'J514' } else { 'J511' }
if (!(Test-Path -LiteralPath $TransportDll -PathType Leaf)) { throw '请使用含 bm_steam.dll 的安装包。' }

function Test-GameCall([uint32] $Site, [uint32] $Target) {
    $offset = Get-Offset $Site
    return $bytes[$offset] -eq 0xE8 -and $Site + 5 + [BitConverter]::ToInt32($bytes, $offset + 1) -eq $Target
}

function Get-BuildRva([uint32] $J511, [uint32] $J514, [uint32] $J522, [uint32] $J527) {
    if ($isJ527) { return $J527 }
    if ($isJ522) { return $J522 }
    if ($isJ514) { return $J514 }
    return $J511
}

$header = [BitConverter]::ToInt32($bytes, 0x3c)
$optional = $header + 24
$sectionCount = [BitConverter]::ToUInt16($bytes, $header + 6)
$sections = $optional + [BitConverter]::ToUInt16($bytes, $header + 20)
if ([BitConverter]::ToUInt32($bytes, $header) -ne 0x4550 -or
    [BitConverter]::ToUInt16($bytes, $header + 4) -ne 0x14c -or
    [BitConverter]::ToUInt16($bytes, $optional) -ne 0x10b) { throw "请使用 $gameBuild 的 32 位 Steam 游戏文件。" }
$imports = Get-Offset ([BitConverter]::ToUInt32($bytes, $optional + 104))
$steamOffset = -1
for ($index = 0; $index -lt 64; $index++) {
    $descriptor = $imports + $index * 20
    $nameRva = [BitConverter]::ToUInt32($bytes, $descriptor + 12)
    if (!$nameRva) { break }
    $namePosition = Get-Offset $nameRva
    if ((Get-Name $namePosition) -ine 'steam_api.dll') { continue }
    if ($steamOffset -ge 0) { throw '请核对 Steam 入口。' }
    $steamOffset = $namePosition
    $lookup = [BitConverter]::ToUInt32($bytes, $descriptor)
    if (!$lookup) { $lookup = [BitConverter]::ToUInt32($bytes, $descriptor + 16) }
    $entries = Get-Offset $lookup
    $observed = @(foreach ($entry in 0..63) {
        $rva = [BitConverter]::ToUInt32($bytes, $entries + $entry * 4)
        if (!$rva) { break }
        if ($rva -band 0x80000000) { throw "请核对 $gameBuild 的 Steam 函数表。" }
        Get-Name ((Get-Offset $rva) + 2)
    })
    if ($observed.Count -ne $stockImports.Count -or (Compare-Object $stockImports $observed)) {
        throw "请核对 $gameBuild 的 Steam 函数表。"
    }
}
if ($steamOffset -lt 0) { throw "请核对 $gameBuild 的 Steam 入口。" }
$replacement = $ascii.GetBytes('bm_steam.dll')
$replacement.CopyTo($bytes, $steamOffset)
$bytes[$steamOffset + $replacement.Length] = 0

$alternateBootstrap = $null
$gameBootstrap = $null
$hasChineseMod = $false
if ($FriendsOnly) {
    # The Chinese patch (cn_rep+_3568677664) changes the user profile loader name in place.
    $bootstrapOffset = Get-Offset (Get-BuildRva 0x7A1694 0x7A2754 0x7ab040 0x7ab020)
    $bootstrapName = $ascii.GetString($bytes, $bootstrapOffset, 8)
    $bootstrapCandidate = Join-Path $game 'bootstp.dll'
    foreach ($name in 'cn_rep+_3568677664', 'rgon_cn_rep+_3630337418') {
        $mod = Join-Path $game "mods/$name"
        if ([IO.Directory]::Exists($mod) -and ![IO.File]::Exists((Join-Path $mod 'disable.it'))) { $hasChineseMod = $true }
    }
    if ($bootstrapName -ceq "bootstp`0") {
        if (Test-Path -LiteralPath $bootstrapCandidate -PathType Leaf) {
            $alternateBootstrap = $ascii.GetBytes("userenv`0")
            $gameBootstrap = $bootstrapCandidate
        } else {
            $alternateBootstrap = $ascii.GetBytes("bootstp`0")
            $ascii.GetBytes("userenv`0").CopyTo($bytes, $bootstrapOffset)
        }
    } elseif ($bootstrapName -ceq "userenv`0") {
        if ($hasChineseMod -and (Test-Path -LiteralPath $bootstrapCandidate -PathType Leaf)) {
            $ascii.GetBytes("bootstp`0").CopyTo($bytes, $bootstrapOffset)
            $alternateBootstrap = $ascii.GetBytes("userenv`0")
            $gameBootstrap = $bootstrapCandidate
        } else {
            $alternateBootstrap = $ascii.GetBytes("bootstp`0")
        }
    } else { throw "请核对 $gameBuild 语言补丁入口。" }

    # 本地 Mod 提示与重启提示转到联机准备检查的正常返回。
    $modsPrompt = Get-Offset (Get-BuildRva 0x521108 0x521618 0x527bf8 0x527dd8)
    $restartPrompt = Get-Offset (Get-BuildRva 0x521112 0x521622 0x527c02 0x527de2)
    $rebuild = Get-BuildRva 0x5165b0 0x516aa0 0x51cfa0 0x51d190
    if ([BitConverter]::ToUInt16($bytes, $modsPrompt) -ne 0x2A74 -or
        [BitConverter]::ToUInt16($bytes, $restartPrompt) -ne 0x1274 -or
        !(Test-GameCall (Get-BuildRva 0x50961f 0x509b0f 0x51000f 0x5101df) (Get-BuildRva 0x52a080 0x52a590 0x530b70 0x530d60)) -or
        !(Test-GameCall (Get-BuildRva 0x5098da 0x509dca 0x5102ca 0x51049a) $rebuild) -or
        !(Test-GameCall (Get-BuildRva 0x509c7a 0x50a16a 0x51066a 0x51083a) $rebuild)) {
        throw "请通过 Steam 验证 Repentance+ $gameBuild 的安装文件。"
    }
    $bytes[$modsPrompt + 1] = 0x0a
    $bytes[$restartPrompt + 1] = 0x00

    $previousFriendsExecutable = [byte[]]$bytes.Clone()
    # 设置读取和游戏菜单统一使用 Steam 模式。
    Set-GameInstruction (Get-BuildRva 0x53ABC8 0x53B0E8 0x541728 0x5418f8) @(0x8B,0x75,0x08,0x89,0xB1,0xC0,0x00,0x00,0x00) @(0x6A,0x01,0x5E)
    # 跨平台确认窗口直接返回，联机服务选择固定走 Steam。
    Set-GameInstruction (Get-BuildRva 0x59A2FE 0x59A96E 0x5a22ee 0x5a24ee) @(0x0F,0x85,0x8F,0x00,0x00,0x00) @(0xE9,0xD8,0x00,0x00,0x00,0x90)
    Set-GameInstruction (Get-BuildRva 0x643014 0x643684 0x64b274 0x64b474) @(0x74,0x45,0x80,0x0D) @(0xEB,0x45)
    # EOS 富状态邀请入口直接返回。
    $invite = if ($isJ522 -or $isJ527) { @(0x55,0x8B,0xEC,0x56,0x8B,0x75,0x08) } else { @(0x55,0x8B,0xEC,0x6A,0xFF,0x68) }
    Set-GameInstruction (Get-BuildRva 0x66FE50 0x6704A0 0x678270 0x678400) $invite @(0xC2,0x04,0x00)
}

$programFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$installName = if ($FriendsOnly) { "$gameBuild-Friends" } else { $gameBuild }
$defaultRoot = Join-Path $programFiles 'BetterMultiplayer/Native-P2P'
$installRoot = if ($InstallRoot) { [IO.Path]::GetFullPath($InstallRoot) } else { $defaultRoot }
$install = Join-Path $installRoot $installName
$ordinaryProcess = 'isaac-ng.bettermultiplayer-p2p'
$friendsProcess = 'isaac-ng.bettermultiplayer-p2p-mods'
$processName = if ($FriendsOnly) { $friendsProcess } else { $ordinaryProcess }
$exe = Join-Path $install "$processName.exe"
$bridge = Join-Path $install 'bm_steam.dll'
$transportLog = Join-Path $install 'transport.log'
$linkedDirectories = 'resources', 'mods', 'data', 'tools'
$linksReady = $true
foreach ($name in $linkedDirectories) {
    $source = Join-Path $game $name
    if (![IO.Directory]::Exists($source)) { continue }
    $link = Join-Path $install $name
    if (!(Test-Path -LiteralPath $link)) {
        $linksReady = $false
        continue
    }
    $existing = Get-Item -LiteralPath $link -Force
    if ($existing.LinkType -ne 'Junction' -or $source -notin @($existing.Target)) {
        throw "请检查联机副本的 $name 路径。"
    }
}
$gameDlls = @(Get-ChildItem -LiteralPath $game -Filter '*.dll' -File | Where-Object Name -ne 'bm_steam.dll')
$dllsReady = $true
foreach ($dll in $gameDlls) {
    if (![IO.File]::Exists((Join-Path $install $dll.Name))) { $dllsReady = $false }
}
$sameExecutable = [BetterMultiplayer.FileBytes]::Matches($exe, $bytes)
$requiresPreparation = !$linksReady -or !$dllsReady -or !(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath $bridge -PathType Leaf)
$transportBytes = [IO.File]::ReadAllBytes($TransportDll)
$sameTransport = [BetterMultiplayer.FileBytes]::Matches($bridge, $transportBytes)
$sameBootstrap = !$gameBootstrap -or
    [BetterMultiplayer.FileBytes]::Matches((Join-Path $install 'bootstp.dll'), [IO.File]::ReadAllBytes($gameBootstrap))
$language = Join-Path $game 'language_unlocker.dll'
$sameLanguage = ![IO.File]::Exists($language) -or
    [BetterMultiplayer.FileBytes]::Matches((Join-Path $install 'language_unlocker.dll'), [IO.File]::ReadAllBytes($language))
$sameSteam = [BetterMultiplayer.FileBytes]::Matches((Join-Path $install 'steam_api.dll'), $steamBytes)
$sameMarker = !($gameBootstrap -or $hasChineseMod) -or [IO.File]::Exists((Join-Path $install 'cn_check_bypass.it'))
if ($FriendsOnly -and (!$sameTransport -or !$sameExecutable -or !$sameBootstrap -or !$sameLanguage -or !$sameSteam -or !$sameMarker)) {
    $requiresPreparation = $true
}
if ($Action -eq 'Prepare' -or ($Action -eq 'Launch' -and $requiresPreparation)) {
    if (Get-Process -Name $ordinaryProcess, $friendsProcess -ErrorAction SilentlyContinue) { throw '请退出联机副本后再更新。' }
    [void][IO.Directory]::CreateDirectory($install)
    if (Test-Path -LiteralPath $exe -PathType Leaf) {
        if (!$sameExecutable) {
            $canReplace = $FriendsOnly -and [BetterMultiplayer.FileBytes]::Matches($exe, $previousFriendsExecutable)
            if (!$canReplace -and $alternateBootstrap) {
                $otherBootstrapExecutable = [byte[]]$bytes.Clone()
                $alternateBootstrap.CopyTo($otherBootstrapExecutable, $bootstrapOffset)
                $alternateBootstrap.CopyTo($previousFriendsExecutable, $bootstrapOffset)
                $canReplace = [BetterMultiplayer.FileBytes]::Matches($exe, $otherBootstrapExecutable) -or
                    [BetterMultiplayer.FileBytes]::Matches($exe, $previousFriendsExecutable)
            }
            if (!$canReplace) {
                throw '请先把早期联机副本移入备份目录。'
            }
            $temporaryExe = "$exe.$([guid]::NewGuid().ToString('N'))"
            try {
                [IO.File]::WriteAllBytes($temporaryExe, $bytes)
                [IO.File]::Replace($temporaryExe, $exe, [NullString]::Value)
            }
            finally { [IO.File]::Delete($temporaryExe) }
        }
    } else {
        [IO.File]::WriteAllBytes($exe, $bytes)
    }
    $sameExecutable = $true
    foreach ($dll in $gameDlls) {
        Copy-Item -LiteralPath $dll.FullName -Destination (Join-Path $install $dll.Name) -Force
    }
    $dllsReady = $true
    if ($gameBootstrap -or $hasChineseMod) {
        $bypassFile = Join-Path $install 'cn_check_bypass.it'
        if (!(Test-Path -LiteralPath $bypassFile -PathType Leaf)) {
            [IO.File]::WriteAllText($bypassFile, 'Better Multiplayer')
        }
    }
    $sameBootstrap = $sameLanguage = $sameMarker = $true
    foreach ($name in $linkedDirectories) {
        $source = Join-Path $game $name
        $link = Join-Path $install $name
        if ([IO.Directory]::Exists($source) -and !(Test-Path -LiteralPath $link)) {
            New-Item -ItemType Junction -Path $link -Target $source | Out-Null
        }
    }
    $linksReady = $true
    Copy-Item -LiteralPath $TransportDll -Destination $bridge -Force
    $sameTransport = [BetterMultiplayer.FileBytes]::Matches($bridge, $transportBytes)
    if ($Action -eq 'Prepare') {
        Write-Output $exe
        return
    }
}

if (!(Test-Path -LiteralPath $exe -PathType Leaf) -or !(Test-Path -LiteralPath $bridge -PathType Leaf)) {
    throw '请先用 Prepare 建立联机副本。'
}
if (!$linksReady -or !$dllsReady -or !$sameExecutable -or
    !$sameTransport -or
    !$sameBootstrap -or !$sameLanguage -or !$sameMarker -or
    ![BetterMultiplayer.FileBytes]::Matches((Join-Path $install 'steam_api.dll'), $steamBytes)) {
    throw '请重新核对联机副本并运行 Prepare。'
}
if ($Action -eq 'Verify') {
    Write-Output "已验证 $gameBuild 独立 Steam P2P 副本 $exe"
    return
}

$running = Get-Process -Name 'isaac-ng', $ordinaryProcess, $friendsProcess, 'isaac-ng.bettermultiplayer-1.9.7.19' -ErrorAction SilentlyContinue |
    Where-Object Id -ne $SteamEntryProcessId
if ($running) { throw '请退出已打开的以撒进程。' }
if (!(Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) { throw '请先登录 Steam。' }

$gameArguments = if ($EncodedGameArguments) { [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($EncodedGameArguments)) } else { '' }
$lock = [Threading.Mutex]::new($false, 'Local\BetterMultiplayer-Native-P2P-J511')
$locked = $false
try {
    try { $locked = $lock.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $locked = $true }
    if (!$locked) { throw '已有 Steam P2P 启动脚本在运行。' }
    $syncHelper = Join-Path $PSScriptRoot 'bm_modsync.exe'
    if (![IO.File]::Exists($syncHelper)) { $syncHelper = Join-Path (Split-Path -Parent $TransportDll) 'bm_modsync.exe' }
    if ($FriendsOnly -and ![IO.File]::Exists($syncHelper)) { throw '请检查 bm_modsync.exe。' }
    $syncEnabled = $FriendsOnly
    $rejoin = ''
    $modsOverride = ''
    $applied = ''
    do {
        $start = [Diagnostics.ProcessStartInfo]::new($exe, $gameArguments)
        $gameArguments = ''
        $start.WorkingDirectory = $game
        $start.UseShellExecute = $false
        $start.EnvironmentVariables['SteamAppId'] = '250900'
        $start.EnvironmentVariables['SteamGameId'] = '250900'
        $start.EnvironmentVariables['BETTERMULTIPLAYER_TRANSPORT_LOG'] = $transportLog
        $start.EnvironmentVariables['BETTERMULTIPLAYER_FRIENDS_ONLY'] = if ($FriendsOnly) { '1' } else { '0' }
        foreach ($key in 'BETTERMULTIPLAYER_MODSYNC','BETTERMULTIPLAYER_MODSYNC_REJOIN','BETTERMULTIPLAYER_MODS_ENABLED') {
            $start.EnvironmentVariables.Remove($key)
        }
        if (!$syncEnabled) {
            $process = [Diagnostics.Process]::Start($start)
            try {
                Write-LaunchLog "Started game process $($process.Id)."
                $process.WaitForExit()
                Write-LaunchLog "Game process $($process.Id) exited with code $($process.ExitCode)."
            } finally { $process.Dispose() }
            break
        }
        $session = Join-Path $install ('mod-sync-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($session)
        try {
            if ($applied) { [IO.File]::WriteAllText((Join-Path $session 'applied.txt'), $applied) }
            Invoke-ModSync -Operation prepare -Session $session
            $start.EnvironmentVariables['BETTERMULTIPLAYER_MODSYNC'] = $session
            $start.EnvironmentVariables['BETTERMULTIPLAYER_MODSYNC_REJOIN'] = $rejoin
            if ($modsOverride) { $start.EnvironmentVariables['BETTERMULTIPLAYER_MODS_ENABLED'] = $modsOverride }
            $process = [Diagnostics.Process]::Start($start)
            try {
                $launch = if ($rejoin) { 'Started game for Mod sync rejoin' } else { 'Started game' }
                Write-LaunchLog "$launch process $($process.Id)."
                $rejoin = Wait-ModSyncGame -Process $process -Session $session
            }
            finally { $process.Dispose() }
            if ($rejoin) {
                $modsOverride = Invoke-ModSync -Operation apply -Session $session
                $applied = if ($rejoin -eq '0 0') { '' } else { [IO.File]::ReadAllText((Join-Path $session 'local.txt')) }
            }
        } finally {
            foreach ($file in 'local.txt','applied.txt','installed.txt','blocked-mods.txt','scan.txt','scan-ready.txt','host.txt','plan.txt','plan-ready.txt','check.txt','check-ready.txt','items.txt','apply.txt','error.txt','update.tmp') {
                [IO.File]::Delete((Join-Path $session $file))
            }
            [IO.Directory]::Delete($session)
        }
    } while ($rejoin)
}
finally {
    if ($locked) { $lock.ReleaseMutex() }
    $lock.Dispose()
}
