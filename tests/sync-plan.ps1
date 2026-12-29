param(
    [string] $Helper = (Join-Path $PSScriptRoot '..\dist\Friends-Only\Native-P2P\transport\bm_modsync.exe'),
    [string] $Scratch = [IO.Path]::GetTempPath()
)

$ErrorActionPreference = 'Stop'
$fixture = Join-Path $Scratch ("bm-plan-" + [guid]::NewGuid().ToString('N'))
$hostRoot = Join-Path $fixture 'server'
$client = Join-Path $fixture 'client'
$token = '444 1 98765'

function New-TestMod([string] $game, [string] $id, [string] $version, [string] $name) {
    $dir = Join-Path $game "mods\demo$id"
    [void][IO.Directory]::CreateDirectory($dir)
    [IO.File]::WriteAllText("$dir\metadata.xml", "<metadata><name>$name</name><directory>demo$id</directory><id>$id</id><version>$version</version></metadata>")
    [IO.File]::WriteAllText("$dir\main.lua", "return {}")
}

function Test-SyncPlan([string] $reason, [string] $ids = '', [string] $left = '1', [string] $right = '1') {
    & $Helper scan $hostRoot "$hostRoot\session" $left
    if ($LASTEXITCODE) { throw 'host scan' }
    & $Helper scan $client "$client\session" $right
    if ($LASTEXITCODE) { throw 'client scan' }
    Copy-Item -LiteralPath "$hostRoot\session\local.txt" -Destination "$client\session\host.txt" -Force
    & $Helper plan $client "$client\session" $token
    if ($LASTEXITCODE) { throw "plan $reason" }
    $plan = [IO.File]::ReadAllLines("$client\session\plan-ready.txt")
    if ($plan.Length -ne 3 -or $plan[0] -cne $token -or $plan[1] -cne $reason -or $plan[2] -cne $ids) {
        throw "expected $reason $ids, got $plan"
    }
}

foreach ($game in $hostRoot, $client) {
    [void][IO.Directory]::CreateDirectory("$game\session")
    [void][IO.Directory]::CreateDirectory("$game\data\demo1234567890")
}
Test-SyncPlan ready
Test-SyncPlan enable '' 1 0
Test-SyncPlan disable '' 0 1
New-TestMod $hostRoot 3127536138 '1' 'REPENTOGON installer notice'
& $Helper prepare $hostRoot "$hostRoot\session" 1
if ($LASTEXITCODE -or [IO.File]::ReadAllText("$hostRoot\session\blocked-mods.txt") -notmatch 'demo3127536138') {
    throw 'REPENTOGON notice catalog'
}
Test-SyncPlan ready
New-TestMod $hostRoot 1234567890 '1' '示例'
Test-SyncPlan install '1234567890'
New-TestMod $client 1234567890 '0' 'Demo'
Test-SyncPlan install '1234567890'
[IO.File]::WriteAllText("$client\session\items.txt", "1234567890" + [char]9 + "$client\mods\demo1234567890")
& $Helper check $client "$client\session" $token 2>$null
if ($LASTEXITCODE -eq 0) { throw 'Cached version validation' }
[IO.File]::WriteAllText("$client\session\items.txt", "1234567890" + [char]9 + "$hostRoot\mods\demo1234567890")
& $Helper check $client "$client\session" $token
if ($LASTEXITCODE -or [IO.File]::ReadAllText("$client\session\check-ready.txt") -cne $token) { throw 'Cached version check' }
if (Test-Path -LiteralPath "$client\BetterMultiplayerBackups") { throw 'Preflight staged files' }
New-TestMod $client 1234567890 '1' 'Demo'
Test-SyncPlan ready
[IO.File]::WriteAllText("$client\mods\demo1234567890\disable.it", '')
Test-SyncPlan list
[IO.File]::WriteAllText("$client\session\items.txt", '')
& $Helper apply $client "$client\session" 1
if ($LASTEXITCODE) { throw 'apply list' }
Test-SyncPlan ready
[IO.File]::WriteAllText("$hostRoot\data\demo1234567890\config.json", '{"b":2,"a":1}')
Test-SyncPlan settings
& $Helper check $client "$client\session" $token
if ($LASTEXITCODE -or (Test-Path -LiteralPath "$client\data\demo1234567890\config.json")) { throw 'Settings preflight' }
$config = "$client\data\demo1234567890\config.json"
[IO.File]::WriteAllText($config, '{"a":9}')
$enabled = & $Helper apply $client "$client\session" 1
if ($LASTEXITCODE -or $enabled -ne '1') { throw 'apply settings' }
& $Helper prepare $client "$client\session" 1
if ($LASTEXITCODE -or [IO.File]::ReadAllText($config) -cne '{"a":1,"b":2}') { throw 'late exit save' }
Test-SyncPlan ready
[IO.File]::WriteAllText($config, '{"a":8}')
$detail = Test-SyncPlan settings
if ($detail -notmatch 'demo1234567890/config.json' -or [IO.File]::ReadAllText($config) -cne '{"a":8}') {
    throw 'startup rewrite diagnostics'
}
[IO.File]::WriteAllText($config, '{"b":2, "a":1}')
Test-SyncPlan ready
New-TestMod $hostRoot 2345678901 '1' 'Second'
Test-SyncPlan install '2345678901'
New-TestMod $hostRoot '' '1' 'Local'
& $Helper scan $hostRoot "$hostRoot\session" 1
if ($LASTEXITCODE) { throw 'local mod scan' }
Copy-Item -LiteralPath "$hostRoot\session\local.txt" -Destination "$client\session\host.txt" -Force
& $Helper plan $client "$client\session" $token 2>$null
if ($LASTEXITCODE -eq 0) { throw 'local mod validation' }
Write-Output "Sync plans and restart checks passed in $fixture"
