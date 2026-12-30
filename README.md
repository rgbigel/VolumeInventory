# VolumeInventory

Version: 10.0.2

Windows volume inventory utility written in PowerShell, with documented commands run through `pwsh`, by combining:

- fltmc volumes
- Get-Partition
- bcdedit /enum all /v

It resolves partition metadata for lettered and unlettered volumes (including recovery volumes), marks BCD-referenced volumes, and can export results to CSV.

## Repository Layout

- src/VolumeInventory.ps1: Main script
- scripts/Install-VolumeInventory.ps1: Installer to copy main script into cmd folder
- tests/VolumeInventory.Tests.ps1: Basic parser and contract checks
- docs/CHANGELOG.md: Project changelog
- .github/workflows/ci.yml: GitHub Actions CI

## System Prerequisites

- **Operating System**: Windows 10/11 x64
- **PowerShell**: PowerShell 7 (`pwsh.exe` 7.0+)
- **Git**: Git for Windows
- **Filesystem**: NTFS filesystem (directory links & hardlinks)
- **Privileges**: Administrator privileges required for low-level storage query APIs (`bcdedit`, `fltmc`, `Get-Partition`)

## Usage

Run default table output:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\src\VolumeInventory.ps1
```

Include shadow copy volumes:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\src\VolumeInventory.ps1 -IncludeShadowCopy
```

Show only BCD-referenced volumes:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\src\VolumeInventory.ps1 -OnlyBcdReferenced
```

Export to CSV:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\src\VolumeInventory.ps1 -ExportCsvPath .\out\volumes.csv
```

Return objects for piping:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\src\VolumeInventory.ps1 -PassThru
```

Install (CRP-493): with LCM present nothing is copied; the trampoline `VolumeInventory.cmd` is checked and `LCM_Inventory\DoT` is added to the machine path if missing:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\scripts\Install-VolumeInventory.ps1
```

Standalone package for PCs without LCM, built below `<OneDrive>\DoT` (or `-TargetDir`); `-NoPath` leaves the path unchanged:

```pwsh
pwsh -ExecutionPolicy Bypass -File .\scripts\Install-VolumeInventory.ps1 -Standalone
```

## Development

Parser check:

```pwsh
pwsh -NoProfile -Command "$errors = $null; [System.Management.Automation.Language.Parser]::ParseFile('.\\src\\VolumeInventory.ps1', [ref]$null, [ref]$errors) | Out-Null; if ($errors) { $errors | ForEach-Object { $_.Message }; exit 1 }"
```

Pester tests:

```pwsh
pwsh -NoProfile -Command "Invoke-Pester -Path .\\tests"
```

## Notes

- Shadow copy rows are excluded by default.
- Volumes are matched to partitions by NT device name, lettered or not; equal volume serial numbers do not mix them up (BUG-503).
- Non-volume pseudo devices (`Mailslot`, `Mup`, `NamedPipe`) are filtered out from fltmc output.
- The standalone launcher asks for elevation through UAC; with LCM the trampoline and the daemon do (CRP-493).
- BCD is displayed as `T` for referenced rows and blank otherwise.
- Output includes `VolumeLabel` where available.
- Linux partitions (GPT Linux data, MBR `0x83`) show `ext2`, `ext3`, `ext4`, `xfs` or `btrfs` and their label, read from the superblock with read access only; otherwise `Unknown`. Swap partitions show `LinuxSwap` (CRP-490).
- Linux GPT partitions without NT volume objects are included as synthetic rows (`DiskX-PartY`).
- Default table headings are compact: `Drive`, `Device\`, `Disk #`, `Part.#`.
- Device values are rendered as `Vol N` for `\Device\HarddiskVolumeN`.
- Synthetic device values are compacted:
	- `DiskX-PartY` -> `DX-PY`
	- `DiskX-Unallocated` -> `DX-UnAl`
- Size is shown as `MB` (integer) or `GB` (2 decimals with decimal point).
- Synthetic unallocated rows are included with `Part.#` shown as `-`.
- Final ordering follows physical disk sequence by start offset, so allocated partitions and synthetic unallocated ranges are interleaved as they appear on disk.
- `Role` highlights recognizable categories (`Reco`, `EFI`, `LinuxFS`, `LinuxSwap`).

## Logging (CRP-485, 2026-12-30 09:17:35)

`src/VolumeInventory.ps1 -l` writes the run and the table below `C:\Temp\VolumeInventory` through `LCM_Shared/Modules/Logging.psm1`; `-t` adds the steps. Without these switches the output is unchanged and nothing is written.

## Mounted backup images (2026-12-30 09:26:00)

Volumes of a mounted Macrium image are listed with their drive letter, the role `Image of <drive>` and no disk or partition number; image volumes that cannot be opened are left out. Started without administrator rights, the script runs itself through the LCM daemon, so that `bcdedit` can run.
