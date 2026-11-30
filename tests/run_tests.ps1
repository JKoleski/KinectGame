<#
.SYNOPSIS
Runs the game's and the module's headless suites from this project.

.DESCRIPTION
Imports the project once, then runs every tests/test_*.gd and
addons/utfpr_kinect/tests/test_*.gd, or only the suites passed in -Suite.
test_bridge_integration.gd needs SimBridge running and is skipped.

APPDATA points into a temp folder, so user:// files never touch your real
profile. The folder is deleted when every suite passes, and kept (with its
logs) when one fails or with -Keep.

Exits 0 when every suite exits 0 and prints no "SCRIPT ERROR" line.

.EXAMPLE
./tests/run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
./tests/run_tests.ps1 -Suite test_lobby.gd, test_shadow_receiver.gd -Keep
#>
[CmdletBinding()]
param(
    [string] $Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' }),
    [string[]] $Suite = @(),
    [switch] $Keep
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot

if (-not (Get-Command $Godot -ErrorAction SilentlyContinue)) {
    Write-Host 'Godot not found. Pass -Godot or set GODOT to the Godot 4.7 console executable.' -ForegroundColor Red
    exit 2
}

# Suite name -> res:// path. The game's folder wins when both have a name.
$suites = @{}
Get-ChildItem (Join-Path $project 'addons/utfpr_kinect/tests') -Filter 'test_*.gd' |
    Where-Object Name -ne 'test_bridge_integration.gd' |
    ForEach-Object { $suites[$_.Name] = "res://addons/utfpr_kinect/tests/$($_.Name)" }
Get-ChildItem (Join-Path $project 'tests') -Filter 'test_*.gd' |
    ForEach-Object { $suites[$_.Name] = "res://tests/$($_.Name)" }
if ($Suite.Count -eq 0) {
    $Suite = $suites.Keys | Sort-Object
} else {
    $Suite = $Suite | ForEach-Object { Split-Path -Leaf $_ }
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("kinectgame_tests_" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$logs = Join-Path $scratch 'logs'
New-Item -ItemType Directory -Force $logs, (Join-Path $scratch 'appdata') | Out-Null
$testAppData = Join-Path $scratch 'appdata'

function Invoke-Godot([string] $log, [string[]] $arguments) {
    # cmd does the redirection so the log stays plain bytes (PowerShell 5 would
    # write UTF-16) and Godot's stderr stays out of PowerShell's error stream.
    $quoted = (@($Godot) + $arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    # Only for Godot: left set, a game started later from this window would save to the temp folder.
    $playerAppData = $env:APPDATA
    $env:APPDATA = $testAppData
    & cmd /d /c "$quoted > `"$(Join-Path $logs $log)`" 2>&1"
    $code = $LASTEXITCODE
    $env:APPDATA = $playerAppData
    return $code
}

$rc = Invoke-Godot 'import.log' @('--headless', '--path', $project, '--import')
if ($rc -ne 0) {
    Write-Host "FAIL import exited $rc (see $logs\import.log)" -ForegroundColor Red
    exit 1
}

$failed = 0
foreach ($name in $Suite) {
    $base = [IO.Path]::GetFileNameWithoutExtension($name)
    if (-not $suites.ContainsKey($name)) {
        Write-Host "FAIL  $base  no such suite" -ForegroundColor Red
        $failed++
        continue
    }
    $rc = Invoke-Godot "$base.log" @('--headless', '--path', $project, '-s', $suites[$name])
    $text = Get-Content (Join-Path $logs "$base.log")
    $errors = @($text | Select-String -CaseSensitive -SimpleMatch 'SCRIPT ERROR').Count
    $summary = (@($text | Select-String -CaseSensitive -Pattern 'passed|PASS|FAIL') | Select-Object -Last 1)
    $summary = if ($summary) { $summary.Line.Trim() } else { '' }
    if ($rc -eq 0 -and $errors -eq 0) {
        Write-Host "ok    $base  $summary"
    } else {
        Write-Host "FAIL  $base  exit $rc, $errors SCRIPT ERROR lines  $summary" -ForegroundColor Red
        $failed++
    }
}

if ($failed -eq 0 -and -not $Keep) {
    Remove-Item -Recurse -Force $scratch
    Write-Host "All $($Suite.Count) suites passed."
    exit 0
}
Write-Host "Logs: $logs"
if ($failed -eq 0) {
    Write-Host "All $($Suite.Count) suites passed."
    exit 0
}
Write-Host "$failed of $($Suite.Count) suites failed." -ForegroundColor Red
exit 1
