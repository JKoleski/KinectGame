<#
.SYNOPSIS
Runs the module's test suites in a throwaway host project.

.DESCRIPTION
The addon cannot hold its own project.godot (Godot skips a folder that has
one), so this script builds a host in a temp folder: a minimal project.godot
with the plugin enabled and its two autoloads, and a copy of the addon in
addons/utfpr_kinect. It finishes the host with host_setup.gd, imports it, then
runs every tests/test_*.gd headless, or only the suites passed in -Suite.
test_bridge_integration.gd is skipped because it needs a bridge already
running.

APPDATA points into the host, so user:// files never touch your real settings.
The host is deleted when every suite passes, and kept (with its logs) when one
fails or with -Keep.

Exits 0 when every suite exits 0 and prints no "SCRIPT ERROR" line.

.EXAMPLE
./run_tests.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
./run_tests.ps1 -Suite test_multiplayer.gd -Keep
#>
[CmdletBinding()]
param(
    [string] $Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' }),
    [string[]] $Suite = @(),
    [switch] $Keep
)

$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$addon = Split-Path -Parent $here

if (-not (Get-Command $Godot -ErrorAction SilentlyContinue)) {
    Write-Host 'Godot not found. Pass -Godot or set GODOT to the Godot 4.7 console executable.' -ForegroundColor Red
    exit 2
}
if ($Suite.Count -eq 0) {
    $Suite = Get-ChildItem $here -Filter 'test_*.gd' | Where-Object Name -ne 'test_bridge_integration.gd' | ForEach-Object Name
} else {
    $Suite = $Suite | ForEach-Object { Split-Path -Leaf $_ }
}

$hostDir = Join-Path ([IO.Path]::GetTempPath()) ("utfpr_kinect_host_" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$logs = Join-Path $hostDir 'logs'
$target = Join-Path $hostDir 'addons/utfpr_kinect'
New-Item -ItemType Directory -Force $logs, $target, (Join-Path $hostDir 'appdata') | Out-Null
$env:APPDATA = Join-Path $hostDir 'appdata'

# Copy the addon without git data and .NET build output.
& robocopy $addon $target /E /NFL /NDL /NJH /NJS /NP /XD .git bin obj | Out-Null
if ($LASTEXITCODE -ge 8) {
    Write-Host "FAIL copying the addon (robocopy exit $LASTEXITCODE)" -ForegroundColor Red
    exit 1
}

@'
config_version=5

[application]

config/name="utfpr_kinect test host"
config/features=PackedStringArray("4.7")

[autoload]

UTFKctAccessibilityManager="*res://addons/utfpr_kinect/core/accessibility_manager.gd"
UTFKctInputManager="*res://addons/utfpr_kinect/core/input_manager.gd"

[editor_plugins]

enabled=PackedStringArray("res://addons/utfpr_kinect/plugin.cfg")
'@ | Set-Content -Encoding ascii (Join-Path $hostDir 'project.godot')

function Invoke-Godot([string] $log, [string[]] $arguments) {
    # cmd does the redirection so the log stays plain bytes (PowerShell 5 would
    # write UTF-16) and Godot's stderr stays out of PowerShell's error stream.
    $quoted = (@($Godot) + $arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    & cmd /d /c "$quoted > `"$(Join-Path $logs $log)`" 2>&1"
    return $LASTEXITCODE
}

Write-Host "Host: $hostDir"
# A first import of a fresh project has crashed inside Godot while importing a
# font. Import twice; the second pass must succeed.
$first = Invoke-Godot 'import1.log' @('--headless', '--path', $hostDir, '--import')
$second = Invoke-Godot 'import2.log' @('--headless', '--path', $hostDir, '--import')
if ($first -ne 0) { Write-Host "note: first import exited $first (see $logs\import1.log)" }
if ($second -ne 0) {
    Write-Host "FAIL import exited $second (see $logs\import2.log)" -ForegroundColor Red
    exit 1
}
if ((Invoke-Godot 'host_setup.log' @('--headless', '--path', $hostDir, '-s', 'res://addons/utfpr_kinect/tests/host_setup.gd')) -ne 0) {
    Write-Host "FAIL host_setup.gd (see $logs\host_setup.log)" -ForegroundColor Red
    exit 1
}

$failed = 0
foreach ($name in $Suite) {
    $base = [IO.Path]::GetFileNameWithoutExtension($name)
    $rc = Invoke-Godot "$base.log" @('--headless', '--path', $hostDir, '-s', "res://addons/utfpr_kinect/tests/$name")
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
    Remove-Item -Recurse -Force $hostDir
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
