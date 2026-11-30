<#
.SYNOPSIS
Rebuilds the Kinect bridges, then exports the game as one exe that carries them.

.DESCRIPTION
The game unpacks the bridges beside itself the first time it needs one. The exe
lands in utility-scripts/dist/.

Needs Godot 4.7 with its export templates and the .NET SDK 7.0 or newer.

The sensor bridges compile against the Kinect SDK's reference assembly, found
through KINECTSDK20_DIR and KINECTSDK10_DIR, which the SDK installers set.
Without one, that bridge keeps its committed build in prebuilt/ and the script
prints a warning. A failed compile stops the script.

.EXAMPLE
./utility-scripts/build_release.ps1 -Godot C:\Godot\Godot_v4.7.2-stable_win64_console.exe
#>
[CmdletBinding()]
param(
    [string] $Godot = $(if ($env:GODOT) { $env:GODOT } else { 'godot' })
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$bridges = Join-Path $project 'addons/utfpr_kinect/bridge'
$stage = Join-Path $project 'embedded_bridges'
$dist = Join-Path $PSScriptRoot 'dist'
$output = Join-Path $dist 'City Power.exe'
$preset = 'Windows Desktop'

$sensorBridges = @(
    @{ Name = 'KinectV2Bridge'; Variable = 'KINECTSDK20_DIR' },
    @{ Name = 'KinectV1Bridge'; Variable = 'KINECTSDK10_DIR' }
)

function Remove-Stage {
    if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
}

try {
    foreach ($tool in @($Godot, 'dotnet')) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "$tool not found. Pass -Godot or set GODOT to the Godot 4.7 console executable, and install the .NET SDK."
        }
    }

    $toBuild = @('SimBridge')
    foreach ($sensor in $sensorBridges) {
        $name = $sensor.Name
        $directory = [Environment]::GetEnvironmentVariable($sensor.Variable)
        if (-not [string]::IsNullOrWhiteSpace($directory) -and (Test-Path (Join-Path $directory 'Assemblies/Microsoft.Kinect.dll'))) {
            $toBuild += $name
        } elseif (Test-Path (Join-Path $bridges "prebuilt/$name/$name.exe")) {
            Write-Host "WARNING $name not rebuilt: $($sensor.Variable) has no Assemblies\Microsoft.Kinect.dll. Packing the build in prebuilt/$name." -ForegroundColor Yellow
        } else {
            throw "${name}: $($sensor.Variable) has no Assemblies\Microsoft.Kinect.dll and prebuilt/$name has no exe."
        }
    }

    & (Join-Path $bridges 'build.ps1') -Bridge $toBuild
    if ($LASTEXITCODE -ne 0) { throw 'A bridge failed to build. The output above names it.' }

    Write-Host "== Exporting $preset"
    Remove-Stage
    New-Item -ItemType Directory -Force $stage, $dist | Out-Null
    Copy-Item -Recurse -Force (Join-Path $bridges 'prebuilt/*') $stage
    if (Test-Path -LiteralPath $output) { Remove-Item -LiteralPath $output -Force }

    # The pipe makes PowerShell wait and record the exit code, also for the windowed Godot exe.
    & $Godot --headless --path $project --import | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    & $Godot --headless --path $project --export-release $preset $output | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw 'The export failed. If it names a missing template, install 4.7 export templates through Editor > Manage Export Templates.'
    }
    if (-not (Test-Path -LiteralPath $output)) { throw 'The export reported success but wrote no exe.' }

    Write-Host "Built $output"
    $code = 0
} catch {
    Write-Host "ERROR $_" -ForegroundColor Red
    $code = 1
} finally {
    Remove-Stage
}
exit $code
