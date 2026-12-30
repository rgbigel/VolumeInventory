# VolumeInventory Architecture

Module: Architecture.md
Purpose: Architectural design and dependency layout for VolumeInventory.
Path: docs/Architecture.md
Authors: Rolf
Version: 10.0.0
Changelog:
- 2026-08-16: Initial architecture scaffolding.

---
title: VolumeInventory Architecture
updated: 2026-08-16 00:00:00
created: 2026-08-16 00:00:00
---

## 1. System Context & Responsibilities
`VolumeInventory` provides focused capabilities within the solution workspace.

## 2. Component Design
- **Core Logic**: Maintained under `src`.
- **Linux file systems** (CRP-490, 2026-12-30 11:58:29): `src/LinuxFsAtoms.psm1` reads the superblock of a Linux partition with read access only; it never writes to a disk.
- **Quality Gates**: Enforced via `tools/QualityGates/RepoQualityGates.psm1`.
- **Governance**: Guided by core rules in `.agents/rules/core/`.
