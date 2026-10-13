<#
.SYNOPSIS
Builds the Kinect bridges in Release and copies each one into prebuilt/<Name>/.

.DESCRIPTION
Runs `dotnet build -c Release` for SimBridge, KinectV2Bridge and KinectV1Bridge,
then replaces prebuilt/<Name>/ with the exe, its .config or runtimeconfig, and
every dll it needs except Microsoft.Kinect.dll. The Kinect runtime installs
that assembly into the GAC, and the SDK licence does not list it as
redistributable, so it is never copied.

The sensor bridges need the Kinect SDK reference assembly at build time:
KINECTSDK10_DIR (SDK 1.8) and KINECTSDK20_DIR (SDK 2.0), each with
Assemblies\Microsoft.Kinect.dll under it. The installers set both variables.
-KinectSdk10Dir and -KinectSdk20Dir override them, for example to build against
a copied assembly. A bridge whose SDK is missing is skipped with an error and
the script exits 1; prebuilt/ keeps that bridge's previous build.

.EXAMPLE
./build.ps1
./build.ps1 -Bridge SimBridge
./build.ps1 -KinectSdk10Dir D:\sdk\v1.8\
#>
[CmdletBinding()]
param(
    [ValidateSet('SimBridge', 'KinectV2Bridge', 'KinectV1Bridge')]
    [string[]] $Bridge = @('SimBridge', 'KinectV2Bridge', 'KinectV1Bridge'),
    [string] $KinectSdk10Dir = $env:KINECTSDK10_DIR,
    [string] $KinectSdk20Dir = $env:KINECTSDK20_DIR
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

$spec = @{
    'SimBridge'      = @{ Tfm = 'net7.0'; Sdk = $null; SdkProp = $null; SdkName = $null; Param = $null }
    'KinectV2Bridge' = @{ Tfm = 'net48'; Sdk = $KinectSdk20Dir; SdkProp = 'KINECTSDK20_DIR'; SdkName = 'Kinect for Windows SDK 2.0'; Param = '-KinectSdk20Dir' }
    'KinectV1Bridge' = @{ Tfm = 'net48'; Sdk = $KinectSdk10Dir; SdkProp = 'KINECTSDK10_DIR'; SdkName = 'Kinect for Windows SDK 1.8'; Param = '-KinectSdk10Dir' }
}

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Write-Error 'dotnet was not found on PATH. Install the .NET SDK 7.0 or newer.'
    exit 1
}

$failed = @()
foreach ($name in $Bridge) {
    $s = $spec[$name]
    $project = Join-Path $root "$name/$name.csproj"
    $props = @()
    if ($s.SdkProp) {
        $dir = $s.Sdk
        if ([string]::IsNullOrWhiteSpace($dir)) {
            Write-Host "ERROR ${name}: $($s.SdkName) not found. $($s.SdkProp) is not set. Install the SDK or pass $($s.Param) <dir>." -ForegroundColor Red
            $failed += $name
            continue
        }
        # MSBuild appends Assemblies\ directly, so the folder needs a trailing
        # separator. It is '/' because a trailing backslash would escape the
        # closing quote when PowerShell quotes a path with spaces for dotnet.
        $dir = $dir.TrimEnd('\', '/') + '/'
        $assembly = Join-Path $dir 'Assemblies\Microsoft.Kinect.dll'
        if (-not (Test-Path $assembly)) {
            Write-Host "ERROR ${name}: $($s.SdkName) reference assembly missing: $assembly does not exist." -ForegroundColor Red
            $failed += $name
            continue
        }
        $props += "-p:$($s.SdkProp)=$dir"
    }

    Write-Host "== Building $name"
    & dotnet build $project -c Release -nologo @props
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR ${name}: dotnet build failed with exit code $LASTEXITCODE." -ForegroundColor Red
        $failed += $name
        continue
    }

    $out = Join-Path $root "$name/bin/Release/$($s.Tfm)"
    $dest = Join-Path $root "prebuilt/$name"
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    New-Item -ItemType Directory -Force $dest | Out-Null
    Get-ChildItem $out -File | Where-Object {
        ($_.Extension -in '.exe', '.dll', '.config' -or $_.Name -like '*.runtimeconfig.json' -or $_.Name -like '*.deps.json') -and
        $_.Name -ne 'Microsoft.Kinect.dll'
    } | Copy-Item -Destination $dest
    Write-Host "   copied to prebuilt/$name/: $((Get-ChildItem $dest).Name -join ', ')"
}

if ($failed.Count -gt 0) {
    Write-Host "Not built: $($failed -join ', '). See bridge/README.md." -ForegroundColor Red
    exit 1
}
Write-Host 'All requested bridges built and copied to prebuilt/.'
exit 0
