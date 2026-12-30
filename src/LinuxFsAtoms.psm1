<#
.SYNOPSIS
  Recognizes the Linux file system of a partition from its superblock, read only.
.DESCRIPTION
  Implementation Choices (CRP-490): ext2/ext3/ext4, xfs and btrfs are told apart by the magic numbers of their
  superblocks. The disk is opened with read access only. Anything else is reported as Unknown, never guessed.
.NOTES
  Module: VolumeInventory/LinuxFsAtoms
  Purpose: Linux file system detection for VolumeInventory.
  Path: VolumeInventory/src/LinuxFsAtoms.psm1
  Authors: Rolf, Claude
  Version: 1.0.0
  Date: 2026-12-30 11:58:29
  Caveats: reading a physical disk needs administrator rights.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Far enough for the btrfs superblock at 64 KiB and its label; a multiple of the 4 KiB sector size
$headerLength = 69632

function Test-Magic {
    param([byte[]]$Bytes, [int]$Offset, [byte[]]$Magic)

    if ($Bytes.Length -lt $Offset + $Magic.Length) { return $false }
    for ($i = 0; $i -lt $Magic.Length; $i++) {
        if ($Bytes[$Offset + $i] -ne $Magic[$i]) { return $false }
    }
    return $true
}

function Get-Label {
    param([byte[]]$Bytes, [int]$Offset, [int]$Length)

    if ($Bytes.Length -lt $Offset + $Length) { return $null }
    $text = [Text.Encoding]::UTF8.GetString($Bytes, $Offset, $Length)
    $end = $text.IndexOf([char]0)
    if ($end -ge 0) { $text = $text.Substring(0, $end) }
    if ($text) { return $text }
    return $null
}

function ConvertFrom-LinuxSuperblock {
    <#
    .SYNOPSIS
      File system and label from the first bytes of a partition.
    #>
    [CmdletBinding()]
    param([byte[]]$Bytes)

    $fileSystem = 'Unknown'
    $label = $null
    if (Test-Magic -Bytes $Bytes -Offset 0 -Magic ([Text.Encoding]::ASCII.GetBytes('XFSB'))) {
        $fileSystem = 'xfs'
        $label = Get-Label -Bytes $Bytes -Offset 108 -Length 12
    }
    elseif (Test-Magic -Bytes $Bytes -Offset 65600 -Magic ([Text.Encoding]::ASCII.GetBytes('_BHRfS_M'))) {
        $fileSystem = 'btrfs'
        $label = Get-Label -Bytes $Bytes -Offset 65835 -Length 256
    }
    elseif (Test-Magic -Bytes $Bytes -Offset 1080 -Magic ([byte[]](0x53, 0xEF))) {
        # ext superblock at 1024: the feature flags tell the three generations apart
        $compatible = [BitConverter]::ToUInt32($Bytes, 1116)
        $incompatible = [BitConverter]::ToUInt32($Bytes, 1120)
        $readOnlyCompatible = [BitConverter]::ToUInt32($Bytes, 1124)
        $fileSystem = if (($incompatible -band 0x2C0) -or ($readOnlyCompatible -band 0x478)) { 'ext4' }
        elseif ($compatible -band 0x4) { 'ext3' }
        else { 'ext2' }
        $label = Get-Label -Bytes $Bytes -Offset 1144 -Length 16
    }
    [PSCustomObject]@{ FileSystem = $fileSystem; VolumeLabel = $label }
}

function Get-LinuxFileSystem {
    <#
    .SYNOPSIS
      File system and label of the partition that starts at Offset on a physical disk; read access only.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$DiskNumber,
        [Parameter(Mandatory)][long]$Offset
    )

    $bytes = [byte[]]::new($headerLength)
    try {
        $stream = [IO.FileStream]::new("\\.\PhysicalDrive$DiskNumber", [IO.FileMode]::Open, [IO.FileAccess]::Read,
            [IO.FileShare]::ReadWrite)
        try {
            $null = $stream.Seek($Offset, [IO.SeekOrigin]::Begin)
            $stream.ReadExactly($bytes, 0, $bytes.Length)
        }
        finally { $stream.Dispose() }
    }
    catch {
        Write-Warning ("Disk {0} at byte {1} cannot be read: {2}" -f $DiskNumber, $Offset, $_.Exception.Message)
        return [PSCustomObject]@{ FileSystem = 'Unknown'; VolumeLabel = $null }
    }
    ConvertFrom-LinuxSuperblock -Bytes $bytes
}

Export-ModuleMember -Function ConvertFrom-LinuxSuperblock, Get-LinuxFileSystem
