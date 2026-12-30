# VolumeInventory Changelog

Module: Changelog.md
Purpose: Record of version changes, fixes, and enhancements for VolumeInventory.
Path: docs/Changelog.md
Authors: Rolf
Version: 10.0.2
Changelog:
- 2026-08-21: Bumped version to 2.5.1 and aligned LCM baseline.
- 2026-08-16: Initial changelog created.

---
title: VolumeInventory Changelog
updated: 2026-08-21 00:00:00
created: 2026-08-16 00:00:00
---

## [10.0.2] - 2026-12-30 18:24:48
### Fixed
- BUG-503: volumes with equal serial numbers no longer share one disk and partition number; volumes are matched to partitions by NT device name.

## [2.5.1] - 2026-08-21
### Changed
- Advanced version to 2.5.1 (+0.0.1 patch release).
- Synchronized governance baseline to v5.0.1, normalized docs structure, and updated .gitignore entries.

## [1.0.0] - 2026-08-16
### Added
- Initial onboarding into Lifecycle Model (LCM) governance ecosystem.
- Configured immutable core rule links and local override manifests.
- Instantiated readiness validation suite.
