[CmdletBinding()]
param(
    [switch]$Standalone,
    [string]$TargetDir = "",
    [switch]$NoPath,
    [switch]$NoElevation,
    [Alias("h","?")]
    [switch]$HelpMode
)

# File:       Install-VolumeInventory.ps1
# Version:    10.0.1
# Author:     Rolf
# Created:    2026-05-27 00:00:00
# Updated:    2026-12-30 12:28:32
# Purpose:
#   Installs the VolumeInventory command through LCM_Shared/Modules/Install.psm1.
# Rationale (CRP-493):
#   With LCM the trampoline LCM_Inventory\DoT\VolumeInventory.cmd is the installed command; only the machine path is
#   checked. Without LCM a standalone package with the needed modules is built below <OneDrive>\DoT.
# Parameters:
#   -Standalone        Build the standalone package although LCM is present.
#   -TargetDir <path>  Folder of the standalone package. Default: <OneDrive>\DoT
#   -NoPath            Change no path variable.
#   -NoElevation       Never ask for elevation.

if ($HelpMode) {
    Get-Help $PSCommandPath -Full
    exit 0
}

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$sourceRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Import-Module -Name (Join-Path $sourceRoot "LCM_Shared\Modules\Install.psm1") -Force

$settings = @{
    ToolName = "VolumeInventory"; SourceRoot = $sourceRoot; Entry = "VolumeInventory\src\VolumeInventory.ps1"
    Include  = "VolumeInventory\src", "LCM_Shared\Modules\*.psm1"
    Elevated = $true; Standalone = $Standalone; TargetRoot = $TargetDir
}
$result = Install-LcmTool @settings
Write-Host ("{0}: {1}" -f $result.Mode, $result.Command) -ForegroundColor Green

if ($result.Sandbox) {
    Write-Host "LCM sandbox: no path variable is changed."
}
elseif ($result.InPath) {
    Write-Host ("Already in the {0} path: {1}" -f $result.PathScope, $result.PathFolder)
}
elseif ($NoPath) {
    Write-Host ("Not in the {0} path, left as it is (-NoPath): {1}" -f $result.PathScope, $result.PathFolder)
}
else {
    if ($result.PathScope -eq "Machine") {
        Import-Module -Name (Join-Path $sourceRoot "LCM_Shared\Modules\Elevation.psm1") -Force
        $elevation = Invoke-LcmElevatedInstaller -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -NoElevation:$NoElevation
        if (-not $elevation.Continue) { exit $elevation.ExitCode }
    }
    $null = Add-LcmPathEntry -Folder $result.PathFolder -Scope $result.PathScope
    Write-Host ("Added to the {0} path (new consoles): {1}" -f $result.PathScope, $result.PathFolder)
}
