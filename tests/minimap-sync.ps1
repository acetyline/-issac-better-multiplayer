param(
    [Parameter(Mandatory)] [string] $Workshop,
    [string] $Helper = (Join-Path $PSScriptRoot '..\dist\Friends-Only\Native-P2P\transport\bm_modsync.exe')
)

$ErrorActionPreference = 'Stop'
$map = (Resolve-Path -LiteralPath (Join-Path $Workshop '1978904635')).Path
$plus = (Resolve-Path -LiteralPath (Join-Path $Workshop '3813175350')).Path
$work = Join-Path ([IO.Path]::GetTempPath()) ('bm-map-test-' + [guid]::NewGuid().ToString('N'))
$server = Join-Path $work 'server'
$client = Join-Path $work 'client'
$localMap = 'mods\minimapi_1978904635'
$utf8 = [Text.UTF8Encoding]::new($false)

function Invoke-MapSyncTest([string] $action, [string] $root) {
    & $Helper $action $root "$root\session" 1
    if ($LASTEXITCODE) { throw "$action $root" }
}

function Test-MapProfiles {
    foreach ($root in $server, $client) {
        Invoke-MapSyncTest scan $root
        $profile = [IO.File]::ReadAllLines("$root\session\local.txt")
        if ($profile[1] -ne '1978904635,3813175350') { throw $profile[1] }
        if ($profile[3] -cne $expected) { throw "Profile mismatch $root" }
        if ([IO.File]::ReadAllText("$root\data\minimapi\save1.dat") -cne $root) { throw "Save changed $root" }
    }
}

foreach ($root in $server, $client) {
    foreach ($directory in 'session', 'mods', 'data\minimapi') {
        [void][IO.Directory]::CreateDirectory((Join-Path $root $directory))
    }
    [IO.File]::WriteAllText("$root\data\minimapi\save1.dat", $root, $utf8)
    [IO.File]::WriteAllText("$root\mods\bettermultiplayer-client-only.txt", '1978904635', $utf8)
}
Copy-Item -LiteralPath $plus -Destination "$server\mods\goodtripplus_3813175350" -Recurse
[IO.File]::WriteAllText("$server\session\host.txt", 'MiniMAPI', $utf8)
[IO.File]::WriteAllText("$server\session\items.txt", "1978904635" + [char]9 + $map, $utf8)
Invoke-MapSyncTest check $server
if (Test-Path -LiteralPath "$server\$localMap") { throw 'MiniMAPI preflight wrote files' }
Invoke-MapSyncTest apply $server
Invoke-MapSyncTest scan $server
$expected = [IO.File]::ReadAllLines("$server\session\local.txt")[3]
Copy-Item -LiteralPath "$server\session\local.txt" -Destination "$client\session\host.txt"
[IO.File]::WriteAllLines("$client\session\items.txt", [string[]]@(
    ('1978904635' + [char]9 + $map), ('3813175350' + [char]9 + $plus)
), $utf8)
Invoke-MapSyncTest check $client
if (Test-Path -LiteralPath "$client\$localMap") { throw 'Guest preflight wrote files' }
Invoke-MapSyncTest apply $client
Test-MapProfiles
foreach ($root in $server, $client) {
    [IO.File]::WriteAllText("$root\$localMap\disable.it", '')
    Invoke-MapSyncTest apply $root
    [IO.File]::WriteAllText("$root\$localMap\scripts\minimapapi\main.lua", '')
    if ($root -eq $client) {
        Invoke-MapSyncTest scan $root
        Invoke-MapSyncTest plan $root
        $plan = [IO.File]::ReadAllLines("$root\session\plan-ready.txt")
        if ($plan[1] -ne 'install' -or $plan[2] -ne '1978904635') { throw "Map repair plan $plan" }
    }
    Invoke-MapSyncTest check $root
    Invoke-MapSyncTest apply $root
    Test-MapProfiles
}
Write-Output "MiniMAPI install, enable, repair and save retention passed in $work"
