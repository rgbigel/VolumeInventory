# Implementation Plan CRP-490

Date: 2026-12-30 11:59:15

1. New atom `src/LinuxFsAtoms.psm1`: superblock recognition (ext2/3/4, xfs, btrfs) and a read-only disk read.
2. `src/VolumeInventory.ps1`: Linux partitions (GPT Linux data, MBR 0x83) take file system and label from it, else `Unknown`.
3. Tests on built byte images; README and Architecture updated; elevated run through the daemon.

The logic is kept outside the script because the script already exceeds 500 lines; splitting the rest is not part of this item.
