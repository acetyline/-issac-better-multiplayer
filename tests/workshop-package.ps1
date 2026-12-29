param(
    [Parameter(Mandatory)] [string] $Package,
    [string] $Helper = (Join-Path $PSScriptRoot '..\dist\Friends-Only\Native-P2P\transport\bm_modsync.exe'),
    [string] $PreviousHelper
)

$ErrorActionPreference = 'Stop'
$game = Join-Path ([IO.Path]::GetTempPath()) ('bm-workshop-' + [guid]::NewGuid().ToString('N'))
$session = Join-Path $game 'session'
$item = Join-Path $game 'mods\bettermultiplayer_3844818566'
[void][IO.Directory]::CreateDirectory($session)
[void][IO.Directory]::CreateDirectory($item)
foreach ($file in 'main.lua','metadata.xml') {
    Copy-Item -LiteralPath (Join-Path $Package $file) -Destination $item
}
$path = Join-Path $item 'metadata.xml'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$original = [IO.File]::ReadAllText($path, $utf8)
if ($original -notmatch '^<\?xml\s+[^?]*\bencoding\s*=\s*([''"])utf-8\1') { throw 'Expected UTF-8 XML declaration' }

function Test-WorkshopScan([string] $program) {
    foreach ($action in 'prepare','scan') {
        & $program $action $game $session 1
        if ($LASTEXITCODE -or [IO.File]::ReadAllText("$session\installed.txt") -cne '3844818566') {
            throw "Workshop $action failed"
        }
    }
    if ([IO.File]::ReadAllLines("$session\local.txt")[1] -cne '') { throw 'Companion in shared mod list' }
}

Test-WorkshopScan $Helper
if ($PreviousHelper) { Test-WorkshopScan $PreviousHelper }
$body = $original.Substring($original.IndexOf('?>') + 2)
foreach ($case in @(
    @{ Header = "<?xml version='1.0' encoding='utf8'?>"; Encoding = $utf8 },
    @{ Header = '<?xml version="1.0" encoding = "UTF8"?>'; Encoding = [Text.UTF8Encoding]::new($true, $true) },
    @{ Header = "<?xml version='1.0' encoding='utf-16'?>"; Encoding = [Text.Encoding]::Unicode }
)) {
    [IO.File]::WriteAllText($path, $case.Header + $body, $case.Encoding)
    $bytes = [IO.File]::ReadAllBytes($path)
    Test-WorkshopScan $Helper
    if (![Linq.Enumerable]::SequenceEqual[byte]($bytes, [IO.File]::ReadAllBytes($path))) { throw 'Metadata changed' }
}

$alias = "<?xml version='1.0' encoding='utf8'?>"
foreach ($bad in '<metadata>', ('<!DOCTYPE metadata>' + $body), ('<metadata>' + ('x' * 1048576) + '</metadata>')) {
    [IO.File]::WriteAllText($path, $alias + $bad, $utf8)
    & $Helper prepare $game $session 1 2>$null
    if ($LASTEXITCODE -eq 0) { throw 'XML validation' }
}
[IO.File]::WriteAllBytes($path, [byte[]]($utf8.GetBytes($alias + '<metadata>') + 255 + $utf8.GetBytes('</metadata>')))
& $Helper prepare $game $session 1 2>$null
if ($LASTEXITCODE -eq 0) { throw 'Invalid UTF-8' }
Write-Output 'Workshop package, metadata encodings and XML validation passed.'
