# Walkthrough CRP-490

Date: 2026-12-30 11:59:15

- Parse: 0 errors (script, module, tests).
- Pester `tests`: 11 passed, 0 failed. The script test runs without administrator rights and warns that bcdedit and the disk read are refused (expected).
- Elevated run through the daemon: exit 0; disk 2 partition 2 (119.12 GB) shows file system `ext4`, no label, role `LinuxFS`.
- xfs and btrfs are verified on built byte images only; no such partition is present.
