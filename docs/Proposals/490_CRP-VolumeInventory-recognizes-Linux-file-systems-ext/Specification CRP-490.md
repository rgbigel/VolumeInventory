# Specification: CRP-490

Module: docs/Proposals/490_CRP-VolumeInventory-recognizes-Linux-file-systems-ext/Specification CRP-490.md  
Purpose: VolumeInventory recognizes Linux file systems (ext, btrfs, xfs), read only  
Path: VolumeInventory/docs/Proposals/490_CRP-VolumeInventory-recognizes-Linux-file-systems-ext/Specification CRP-490.md  
Authors: rgbig, Claude  
Version: 11.0  
Status: In Review  
Date: 2026-12-30 11:55:58

```yaml
CRP-ID: CRP-490
Title: VolumeInventory recognizes Linux file systems (ext, btrfs, xfs), read only
Scope: VolumeInventory
Baseline-Version: 11.0
Author: rgbig, Claude
Date: 2026-12-30 11:55:58
Status: In Review
Plan-State: in_review
Progress-State: verification
Priority: 4
App-ID: None
```

---

## 1. Executive Summary & Intent
Operator 2026-12-30: VolumeInventory recognizes Linux file systems, read only: ext2/ext3/ext4, btrfs and xfs, with volume label.
Finding: disk 2 (OCZ-VERTEX4) partition 2, 119.12 GB, GPT type 0fc63daf-8483-4772-8e79-3d69d8477de4 (Linux filesystem data) shows no file system in Windows; the type alone does not say which file system.
Target: detection by superblock magic (ext 0xEF53 at byte 1080, xfs "XFSB" at byte 0, btrfs "_BHRfS_M" at byte 65600) within the existing elevation of VolumeInventory.ps1; report file system and label.
Invariants: the partition is opened for reading only; nothing is ever written to it. An unrecognized or unreadable partition is reported as unknown, never guessed.
Non-goals: mounting, reading files, BootIdentity changes.
- Review: this Specification only (Plan and Walkthrough not written yet).

## 2. Gate 0 Contract
### Target State
Define the observable completed state this proposal will achieve.

### Invariants and Exit Criteria
Define the evidence that proves the target state while preserving applicable governance safeguards.

### Explicit Non-Goals
Define work intentionally excluded from this proposal. When this is ordinary,
evidently scoped work, the default Non-Goal applies: Cause no havoc; ask rather
than invent or infer, and avoid unnecessary complexity.
