[CmdletBinding()]
param(
    [switch]$IncludeShadowCopy,
    [switch]$OnlyBcdReferenced,
    [switch]$PassThru,
    [string]$ExportCsvPath,
    [Alias("l","log")]
    [switch]$LogMode,
    [Alias("t")]
    [switch]$TraceMode,
    [Alias("h","?")]
    [switch]$HelpMode
)

# File:       VolumeInventory.ps1
# Version:    10.0.3
# Author:     Rolf
# Created:    2026-05-27 00:00:00
# Updated:    2026-12-30 18:24:14
# Implementation Choices (BUG-503): a volume is matched to its partition by NT device name, never by serial number.
# Implementation Choices (CRP-490): Linux partitions are read (superblock only, read access) by LinuxFsAtoms.psm1.
# Purpose:
#   Builds a unified volume inventory by combining:
#   - fltmc volumes (NT device names like \Device\HarddiskVolumeN)
#   - Get-Partition (partition type, GPT/MBR type, disk/partition number)
#   - bcdedit /enum all /v (flag whether the volume is referenced by BCD)
#
#   This works for lettered and unlettered volumes, including recovery volumes,
#   by joining through the NT device name of each partition volume path.
# Parameters:
#   -IncludeShadowCopy     Optional switch. If omitted, shadow copy rows are excluded.
#   -OnlyBcdReferenced     Optional switch. If set, only rows referenced by BCD are shown.
#   -PassThru              Optional switch. If set, returns objects instead of table output.
#   -ExportCsvPath <path>  Optional. If specified, exports the final result to CSV.
#   -LogMode (-l)          Optional. Writes the run and the table to a log below C:\Temp\VolumeInventory.
#   -TraceMode (-t)        Optional. As -LogMode, with the steps of the run (CRP-485).
# Outputs:
#   Default: formatted table to host.
#   PassThru: array of PSCustomObject with columns:
#             InBCD, DosName, VolumeName, VolumeLabel, FileSystem, SizeBytes,
#             PartitionType, GptType, MbrType, DiskNumber, PartitionNumber, Role.
# Changelog:
#   2.5.0 - Marked method-clean release pending test and aligned helper function
#           structure with Workspace_GC PowerShell lifecycle methodology.
#   2.0.2 - Final ordering now follows physical disk sequence by start offset,
#           so allocated partitions and synthetic unallocated ranges are interleaved
#           exactly as they appear on disk.
#   2.0.1 - Device\ values now abbreviate synthetic names:
#           DiskX-PartY -> DX-PY, DiskX-Unallocated -> DX-UnAl.
#           Excludes non-volume pseudo devices: Mailslot, Mup, NamedPipe.
#   2.0.0 - Renamed script/repository naming to VolumeInventory.
#           Renamed output headings: BCD, Type, Part.#, Size.
#           Device values now show Vol N instead of HarddiskVolumeN.
#           Default sort changed to Disk # then Part.#.
#           Added synthetic unallocated rows with Part.# shown as '-'.
#           Size column now renders as MB (integer) or GB (2 decimals).
#   1.3.0 - Added Role column (Reco/EFI/LinuxFS/LinuxSwap).
#           Compact default table headings: Drive, Device\, Disk #, Partition #.
#           Default table now shortens device values by dropping '\Device\' prefix.
#   1.2.0 - InBCD display normalized to "T" or blank.
#           Added VolumeLabel output column.
#           Removed IsRecovery output column.
#           Added deterministic LinuxFS/LinuxSwap filesystem hints from partition GPT type.
#   1.0.0 - Initial version.

<#
.SYNOPSIS
    Builds a unified inventory of Windows volumes and partition metadata.

.DESCRIPTION
    Correlates fltmc, partition, and BCD data to present consolidated volume
    rows and optional CSV output.

.PARAMETER HelpMode
    Shows full help and exits.
    Aliases: h, ?
#>

if ($HelpMode) {
    Get-Help $PSCommandPath -Full
    exit 0
}

$ErrorActionPreference = "Stop"

# --- ELEVATION ---------------------------------------------------------------
# bcdedit, fltmc and fsutil need administrator rights. Without them the script runs itself again through the LCM daemon,
# which lists it for elevation; -PassThru keeps the objects of this process and is not redirected (BUG-488).
$isAdministrator = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdministrator -and -not $PassThru) {
    $gitRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
    if (-not (Test-Path -LiteralPath (Join-Path $gitRoot "LCM_Inventory\DoT\do.exe"))) { $gitRoot = "$env:Git_Root" }
    # A standalone package has neither the daemon nor Git_Root (CRP-493)
    $gateway = if ($gitRoot) { Join-Path $gitRoot "LCM_Inventory\DoT\do.exe" } else { "" }
    if ($gateway -and (Test-Path -LiteralPath $gateway)) {
        Import-Module -Name (Join-Path $gitRoot "LCM_Shared\Modules\Elevation.psm1") -Force
        if ($PSBoundParameters.ContainsKey("ExportCsvPath")) {
            $PSBoundParameters["ExportCsvPath"] = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ExportCsvPath)
        }
        $command = 'pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $PSCommandPath,
            (ConvertTo-LcmArgumentText -BoundParameters $PSBoundParameters)
        $output = @(& $gateway $command -elevated -sync -timeout 300 2>&1)
        $code = $LASTEXITCODE
        if (-not @($output | Where-Object { "$_" -match '-elevated refused, nothing was run' }).Count) {
            $output | ForEach-Object { "$_" }
            exit $code
        }
        Write-Warning "The LCM daemon did not grant elevation."
    }
    Write-Warning "Running without administrator rights: BCD flags and most volumes are missing."
}

# --- SHARED MODULES INTEGRATION ----------------------------------------------
$sharedModulesRoot = Join-Path $PSScriptRoot "..\..\LCM_Shared\Modules"
if (-not (Test-Path -LiteralPath $sharedModulesRoot)) {
    $sharedModulesRoot = "$($env:Git_Root)\LCM_Shared\Modules"
}

$volumeMod = Join-Path $sharedModulesRoot "VolumeAtoms.psm1"
$bcdMod = Join-Path $sharedModulesRoot "BcdAtoms.psm1"

if (Test-Path -LiteralPath $volumeMod) { Import-Module -Name $volumeMod -Force }
if (Test-Path -LiteralPath $bcdMod) { Import-Module -Name $bcdMod -Force }
Import-Module -Name (Join-Path $PSScriptRoot "LinuxFsAtoms.psm1") -Force

# Logging through the shared module, only on request (CRP-485)
$LogContext = $null
if ($LogMode -or $TraceMode) {
    Import-Module -Name (Join-Path $sharedModulesRoot "Logging.psm1") -Force
    $logSettings = @{
        ScriptName = "VolumeInventory.ps1"; ScriptVersion = "10.0.3"; EnableLogging = $true; EnableTrace = $TraceMode.IsPresent
        NonInteractive = $true; RepositoryName = "VolumeInventory"; LogFilePrefix = "VolumeInventory"
    }
    $LogContext = Initialize-LogContext @logSettings
    Write-LogHeader -Context $LogContext
}

trap {
    if ($LogContext) {
        Write-LogMessage -Context $LogContext -Level ERROR -Message $_.Exception.Message
        Write-LogFinalStatus -Context $LogContext -Code 1
    }
    break
}

function Get-NtDeviceName {
    # The NT device behind a DOS device name such as C: or Volume{guid}; empty when Windows knows none
    [CmdletBinding()]
    param([string]$DosDeviceName)
    if (-not ('LcmVolumeNames' -as [type])) {
        Add-Type -TypeDefinition 'using System.Runtime.InteropServices; using System.Text; public static class LcmVolumeNames { [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern uint QueryDosDevice(string name, StringBuilder target, uint size); }'
    }
    $target = [System.Text.StringBuilder]::new(1024)
    if ([LcmVolumeNames]::QueryDosDevice($DosDeviceName, $target, 1024)) { return $target.ToString() }
    return $null
}

function Get-DriveLetterByDevice {
    # fltmc names no letter for the volumes of a mounted image; Windows knows which device each letter stands for
    [CmdletBinding()]
    param()
    $letters = @{}
    foreach ($letter in [char[]](65..90)) {
        $target = Get-NtDeviceName -DosDeviceName "${letter}:"
        if ($target) { $letters[$target] = "${letter}:" }
    }
    $letters
}

function Set-ImageVolumeRows {
    # A volume of a mounted backup image (Macrium: \Device\MimVolumeNNN) has the serial number of its original, so it
    # must not take the original's place on the disk. Returns the rows; image volumes that cannot be opened are left out.
    [CmdletBinding()]
    param(
        [object[]]$Rows,
        [hashtable]$LetterByDevice
    )
    foreach ($row in @($Rows)) {
        if ($row.VolumeName -notmatch '^\\Device\\MimVolume\d+$') { $row; continue }
        $letter = $LetterByDevice[$row.VolumeName]
        # Neither a letter nor a serial number: the volume cannot be opened and is left out (operator 2026-12-30)
        if (-not $letter -and -not $row.Serial) { continue }
        $original = @($Rows | Where-Object {
                $_.VolumeName -notmatch '\\MimVolume' -and $row.Serial -and $_.Serial -eq $row.Serial
            })
        $row.DosName = $letter
        $row.Role = if (-not $original.Count) { "Image" }
        elseif ($original[0].DosName) { "Image of $($original[0].DosName)" }
        else { "Image of $($original[0].VolumeName -replace '^\\Device\\HarddiskVolume', 'Vol ')" }
        foreach ($name in 'DiskNumber', 'PartitionNumber', 'StartOffset', 'PartitionType', 'GptType', 'MbrType') { $row.$name = $null }
        $row
    }
}

function Get-VolumeFsInfo {
    [CmdletBinding()]
    param([string]$Path)

    $result = [PSCustomObject]@{
        SerialHex      = $null
        VolumeLabel    = $null
        FileSystemName = $null
    }

    try {
        $text = fsutil fsinfo volumeinfo $Path 2>$null | Out-String
        if ($text -match '(?im)^\s*Volume Serial Number\s*:\s*0x([0-9a-f]+)\s*$') {
            $result.SerialHex = $matches[1].ToLower()
        }

        if ($text -match '(?im)^[ \t]*Volume Name[ \t]*:[ \t]*(.*)$') {
            $label = $matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($label)) {
                $result.VolumeLabel = $label
            }
        }

        if ($text -match '(?im)^[ \t]*File System Name[ \t]*:[ \t]*(.*)$') {
            $fsName = $matches[1].Trim()
            if (-not [string]::IsNullOrWhiteSpace($fsName)) {
                $result.FileSystemName = $fsName
            }
        }
    }
    catch {
    }

    return $result
}

function Get-BcdReferencedNtVolumes {
    [CmdletBinding()]
    param()

    $bcdEdit = Join-Path $env:WINDIR "System32\bcdedit.exe"
    $all = & $bcdEdit /enum all /v 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "bcdedit /enum all /v failed or requires administrator privileges. Continuing without BCD reference flags."
        if ($LogContext) { Write-LogMessage -Context $LogContext -Level WARN -EmitToHost $false -Message "No BCD reference flags: bcdedit failed or lacks rights." }
        return @()
    }

    # bcdedit names a volume by its device or, when it has one, by its drive letter (BUG-488)
    $deviceByLetter = @{}
    foreach ($entry in (Get-DriveLetterByDevice).GetEnumerator()) { $deviceByLetter[$entry.Value] = $entry.Key }
    $volumes = $all -split "`r?`n" |
        ForEach-Object {
            if ($_ -match '^\s*(device|osdevice)\s+partition=(\\Device\\HarddiskVolume\d+|[A-Za-z]:)') {
                $target = $matches[2]
                if ($target.Length -eq 2) { $deviceByLetter[$target.ToUpperInvariant()] } else { $target }
            }
        } |
        Sort-Object -Unique

    return @($volumes)
}

function Get-PartitionMetaByDevice {
    # Keyed by NT device name: serial numbers are not unique (a restored or cloned volume keeps its serial, BUG-503)
    [CmdletBinding()]
    param()

    $map = @{}

    Get-Partition | ForEach-Object {
        $partition = $_
        $accessPaths = @($partition.AccessPaths | Where-Object { $_ -match '^\\\\\?\\Volume\{[^}]+\}\\$' })

        foreach ($accessPath in $accessPaths) {
            $device = Get-NtDeviceName -DosDeviceName $accessPath.Substring(4).TrimEnd('\')
            if (-not $device) { continue }

            $map[$device] = [PSCustomObject]@{
                PartitionType   = $partition.Type
                GptType         = $partition.GptType
                MbrType         = $partition.MbrType
                DiskNumber      = $partition.DiskNumber
                PartitionNumber = $partition.PartitionNumber
                StartOffset     = [int64]$partition.Offset
                SizeBytes       = $partition.Size
            }
        }
    }

    return $map
}

function Get-FltmcVolumeRows {
    [CmdletBinding()]
    param()

    $rows = fltmc volumes |
        Select-Object -Skip 2 |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object {
            if ($_ -match '^\s*(?<dos>[A-Z]:)?\s*(?<vol>\\Device\\[^\s]+)\s+(?<fs>\S+)\s*(?<status>\S+)?\s*$') {
                $volumeName = $matches['vol']
                if ($volumeName -match '^\\Device\\(Mailslot|Mup|NamedPipe)(\\|$)') {
                    return
                }

                [PSCustomObject]@{
                    DosName    = $matches['dos']
                    VolumeName = $volumeName
                    FileSystem = $matches['fs']
                }
            }
        }

    return @($rows)
}

function Format-SizeText {
    [CmdletBinding()]
    param([Nullable[Int64]]$SizeBytes)

    if ($null -eq $SizeBytes -or $SizeBytes -le 0) {
        return ""
    }

    if ($SizeBytes -lt 1GB) {
        $mb = [Math]::Round(($SizeBytes / 1MB), 0)
        return ("{0} MB" -f [int64]$mb)
    }

    return ("{0:N2} GB" -f ($SizeBytes / 1GB))
}

function Get-UnallocatedRows {
    [CmdletBinding()]
    param()

    $rows = @()
    $disks = @(Get-Disk)
    if (-not $disks -or $disks.Count -eq 0) {
        return $rows
    }

    $allPartitions = @(Get-Partition)
    foreach ($disk in $disks) {
        $diskNumber = $disk.Number
        $diskSize = [int64]$disk.Size
        $partitions = @(
            $allPartitions |
                Where-Object { $_.DiskNumber -eq $diskNumber } |
                Sort-Object -Property Offset
        )

        $cursor = [int64]0
        foreach ($partition in $partitions) {
            $start = [int64]$partition.Offset
            $partSize = [int64]$partition.Size
            if ($start -gt $cursor) {
                $gap = $start - $cursor
                if ($gap -gt 0) {
                    $rows += [PSCustomObject]@{
                        InBCD           = ""
                        DosName         = $null
                        VolumeName      = "Disk$diskNumber-Unallocated"
                        VolumeLabel     = $null
                        FileSystem      = ""
                        StartOffset     = $cursor
                        SizeBytes       = $gap
                        PartitionType   = "Unallocated"
                        GptType         = $null
                        MbrType         = $null
                        DiskNumber      = $diskNumber
                        PartitionNumber = $null
                        Role            = "Unalloc"
                    }
                }
            }

            $end = $start + $partSize
            if ($end -gt $cursor) {
                $cursor = $end
            }
        }

        if ($diskSize -gt $cursor) {
            $tail = $diskSize - $cursor
            if ($tail -gt 0) {
                $rows += [PSCustomObject]@{
                    InBCD           = ""
                    DosName         = $null
                    VolumeName      = "Disk$diskNumber-Unallocated"
                    VolumeLabel     = $null
                    FileSystem      = ""
                    StartOffset     = $cursor
                    SizeBytes       = $tail
                    PartitionType   = "Unallocated"
                    GptType         = $null
                    MbrType         = $null
                    DiskNumber      = $diskNumber
                    PartitionNumber = $null
                    Role            = "Unalloc"
                }
            }
        }
    }

    return $rows
}

$linuxFsGptType = '{0fc63daf-8483-4772-8e79-3d69d8477de4}'
$linuxSwapGptType = '{0657fd6d-a4ab-43c4-84e5-0933c84b4f4f}'
$efiSystemGptType = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
$recoveryGptType = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
$bcdVolumes = Get-BcdReferencedNtVolumes
$partitionMetaByDevice = Get-PartitionMetaByDevice
$fltmcRows = Get-FltmcVolumeRows

if (-not $IncludeShadowCopy) {
    $fltmcRows = @($fltmcRows | Where-Object { $_.VolumeName -notmatch '^\\Device\\HarddiskVolumeShadowCopy\d+$' })
}

$result = @(foreach ($row in $fltmcRows) {
    $sizeBytes = $null
    if ($row.DosName) {
        $drive = $row.DosName.TrimEnd(':')
        try {
            $volume = Get-Volume -DriveLetter $drive -ErrorAction Stop
            if ($volume.Size) {
                $sizeBytes = [int64]$volume.Size
            }
        }
        catch {
        }
    }

    $globalRootPath = "\\?\GLOBALROOT$($row.VolumeName)"
    $fsInfo = Get-VolumeFsInfo -Path $globalRootPath
    $volumeLabel = $fsInfo.VolumeLabel

    $meta = $null
    if ($partitionMetaByDevice.ContainsKey($row.VolumeName)) {
        $meta = $partitionMetaByDevice[$row.VolumeName]
    }

    $partitionType = if ($meta) { $meta.PartitionType } else { $null }
    $gptType = if ($meta) { $meta.GptType } else { $null }
    $mbrType = if ($meta) { $meta.MbrType } else { $null }
    $diskNumber = if ($meta) { $meta.DiskNumber } else { $null }
    $partitionNumber = if ($meta) { $meta.PartitionNumber } else { $null }
    $startOffset = if ($meta) { $meta.StartOffset } else { $null }
    if ($null -eq $sizeBytes -and $meta -and $meta.SizeBytes) {
        $sizeBytes = [int64]$meta.SizeBytes
    }

    $fileSystem = $row.FileSystem
    if ([string]::IsNullOrWhiteSpace($fileSystem) -and -not [string]::IsNullOrWhiteSpace($fsInfo.FileSystemName)) {
        $fileSystem = $fsInfo.FileSystemName
    }

    if ([string]::IsNullOrWhiteSpace($fileSystem) -and $gptType) {
        $gptLower = $gptType.ToString().ToLower()
        if ($gptLower -eq $linuxFsGptType) {
            $fileSystem = "LinuxFS"
        }
        elseif ($gptLower -eq $linuxSwapGptType) {
            $fileSystem = "LinuxSwap"
        }
    }

    $inBcdMarker = if ($bcdVolumes -contains $row.VolumeName) { "T" } else { "" }

    $role = ""
    $gptLower = if ($gptType) { $gptType.ToString().ToLower() } else { "" }
    if ($partitionType -eq 'Recovery' -or $gptLower -eq $recoveryGptType -or $mbrType -eq 39) {
        $role = "Reco"
    }
    elseif ($partitionType -eq 'System' -or $gptLower -eq $efiSystemGptType) {
        $role = "EFI"
    }
    elseif ($gptLower -eq $linuxSwapGptType -or $fileSystem -eq 'LinuxSwap') {
        $role = "LinuxSwap"
    }
    elseif ($gptLower -eq $linuxFsGptType -or $fileSystem -eq 'LinuxFS') {
        $role = "LinuxFS"
    }

    [PSCustomObject]@{
        InBCD           = $inBcdMarker
        DosName         = $row.DosName
        VolumeName      = $row.VolumeName
        VolumeLabel     = $volumeLabel
        FileSystem      = $fileSystem
        StartOffset     = $startOffset
        SizeBytes       = $sizeBytes
        PartitionType   = $partitionType
        GptType         = $gptType
        MbrType         = $mbrType
        DiskNumber      = $diskNumber
        PartitionNumber = $partitionNumber
        Role            = $role
        Serial          = $fsInfo.SerialHex
    }
})

$result = @(Set-ImageVolumeRows -Rows $result -LetterByDevice (Get-DriveLetterByDevice))

$existingDiskPartKeys = @{}
foreach ($row in $result) {
    if ($null -ne $row.DiskNumber -and $null -ne $row.PartitionNumber) {
        $existingDiskPartKeys["$($row.DiskNumber):$($row.PartitionNumber)"] = $true
    }
}

$linuxPartitions = Get-Partition | Where-Object {
    ($_.GptType -and @($linuxFsGptType, $linuxSwapGptType) -contains $_.GptType.ToString().ToLower()) -or $_.MbrType -eq 0x83
}

foreach ($partition in $linuxPartitions) {
    $key = "$($partition.DiskNumber):$($partition.PartitionNumber)"
    if ($existingDiskPartKeys.ContainsKey($key)) { continue }

    $linuxFsHint = if ("$($partition.GptType)".ToLower() -eq $linuxSwapGptType) { "LinuxSwap" } else { "LinuxFS" }
    $detected = if ($linuxFsHint -eq "LinuxSwap") { [PSCustomObject]@{ FileSystem = "LinuxSwap"; VolumeLabel = $null } }
    else { Get-LinuxFileSystem -DiskNumber $partition.DiskNumber -Offset $partition.Offset }
    $sizeBytes = $null
    if ($partition.Size) {
        $sizeBytes = [int64]$partition.Size
    }

    $result += [PSCustomObject]@{
        InBCD           = ""
        DosName         = $null
        VolumeName      = "Disk$($partition.DiskNumber)-Part$($partition.PartitionNumber)"
        VolumeLabel     = $detected.VolumeLabel
        FileSystem      = $detected.FileSystem
        StartOffset     = [int64]$partition.Offset
        SizeBytes       = $sizeBytes
        PartitionType   = $partition.Type
        GptType         = $partition.GptType
        MbrType         = $partition.MbrType
        DiskNumber      = $partition.DiskNumber
        PartitionNumber = $partition.PartitionNumber
        Role            = $linuxFsHint
    }
}

$unallocatedRows = Get-UnallocatedRows
if ($unallocatedRows -and $unallocatedRows.Count -gt 0) {
    $result += $unallocatedRows
}

if ($OnlyBcdReferenced) {
    $result = @($result | Where-Object { $_.InBCD -eq "T" })
}

if (-not [string]::IsNullOrWhiteSpace($ExportCsvPath)) {
    $result | Export-Csv -Path $ExportCsvPath -NoTypeInformation -Encoding UTF8
}

$sortedResult = @(
    $result |
        Sort-Object -Property @(
            @{ Expression = { if ($null -eq $_.DiskNumber) { [int]::MaxValue } else { [int]$_.DiskNumber } }; Descending = $false },
            @{ Expression = { if ($null -eq $_.StartOffset) { [int64]::MaxValue } else { [int64]$_.StartOffset } }; Descending = $false },
            @{ Expression = { if ($null -eq $_.PartitionNumber) { [int]::MaxValue } else { [int]$_.PartitionNumber } }; Descending = $false },
            @{ Expression = { $_.VolumeName }; Descending = $false }
        )
)

if ($LogContext) {
    Write-TraceLog -Context $LogContext -Message ("Rows: {0}" -f $sortedResult.Count)
}

if ($PassThru) {
    if ($LogContext) { Write-LogFinalStatus -Context $LogContext -Code 0; Close-LogContext -Context $LogContext }
    return @(
        $sortedResult |
            Select-Object -Property @(
                'InBCD',
                'DosName',
                'VolumeName',
                'VolumeLabel',
                'FileSystem',
                'StartOffset',
                'SizeBytes',
                'PartitionType',
                'GptType',
                'MbrType',
                'DiskNumber',
                'PartitionNumber',
                'Role'
            )
    )
}

$tableView = $sortedResult |
    Select-Object -Property @(
        @{ Name = 'BCD'; Expression = { $_.InBCD } },
        @{ Name = 'Drive'; Expression = { $_.DosName } },
        @{ Name = 'Device\'; Expression = {
            if ([string]::IsNullOrWhiteSpace($_.VolumeName)) { return $_.VolumeName }
            if ($_.VolumeName -match '^\\Device\\HarddiskVolume(\d+)$') {
                return ("Vol {0}" -f $matches[1])
            }
            if ($_.VolumeName -match '^Disk(\d+)-Part(\d+)$') {
                return ("D{0}-P{1}" -f $matches[1], $matches[2])
            }
            if ($_.VolumeName -match '^Disk(\d+)-Unallocated$') {
                return ("D{0}-UnAl" -f $matches[1])
            }
            return ($_.VolumeName -replace '^\\Device\\', '')
        } },
        @{ Name = 'VolumeLabel'; Expression = { $_.VolumeLabel } },
        @{ Name = 'FileSystem'; Expression = { $_.FileSystem } },
        @{ Name = 'Size'; Expression = { Format-SizeText -SizeBytes $_.SizeBytes } },
        @{ Name = 'Role'; Expression = { $_.Role } },
        @{ Name = 'Type'; Expression = { $_.PartitionType } },
        @{ Name = 'Disk #'; Expression = { $_.DiskNumber } },
        @{ Name = 'Part.#'; Expression = { if ($null -eq $_.PartitionNumber) { '-' } else { $_.PartitionNumber } } }
    ) |
    Format-Table -AutoSize

$tableView
if ($LogContext) {
    Write-Log -Message ("`n" + ($tableView | Out-String -Width 220).TrimEnd()) -LogFile $LogContext.LogPath
    Write-LogFinalStatus -Context $LogContext -Code 0
    Close-LogContext -Context $LogContext
}
