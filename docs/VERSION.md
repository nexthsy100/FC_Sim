# FC_Sim version policy

## Project version

The canonical FC_Sim project version is stored in the repository-root `VERSION` file. It follows Semantic Versioning (`MAJOR.MINOR.PATCH`). The Rust crate version is related implementation metadata, not the sole source of the whole-game version.

Initial project baseline: **0.1.0** (2026-12-17).

## Component inventory

| Component | Recorded version / reference | Source and meaning |
|---|---|---|
| FC_Sim project | `0.1.0` | Root `VERSION`; initial project baseline. |
| FC_Sim native crate | `0.1.0` | `native/Cargo.toml` package version. |
| Open Football core | `1.9.330` | Locked `core` package version in `native/Cargo.lock`. |
| Open Football source | `3e0766d26cab3bf959e1e5d5b5c2307ba545ed14` | Git submodule commit pinned by the FC_Sim repository. |
| Godot | `4.7.1` | Version specified by the project README/build workflow; `project.godot` declares feature compatibility `4.7`. |
| Rust/Cargo | `1.100.1` | Development toolchain version reported for the Windows development environment; not a repository-wide pin. |

## Data baseline

- K League clubs: **29** (K1: 14, K2: 15).
- Current runtime player records: **715**.
- Current provenance breakdown: **322** profile-read (45.0%), **371** position-average estimates (51.9%), **22** position-group mean estimates (3.1%).
- Earlier 698-player validation logs and the 322/376 provenance summary refer to a previous data snapshot. They are historical artifacts and must not be presented as current 715-player validation.
- The native source now asserts 715 player records. The current provenance audit script is `native/audit_kleague_shot_attribute_provenance.ps1`; its generated report must be reviewed before claiming runtime provenance validation is complete.
- Player-data changes should update the data audit evidence and this inventory when the team/player baseline changes.

## Updating versions

1. Update the root `VERSION` for a project release.
2. Add a dated entry to `CHANGELOG.md`.
3. Update this component inventory only when a component version, pinned source revision, toolchain baseline, or verified data baseline changes.
4. Keep upstream Open Football versioning separate from FC_Sim versioning.
5. Do not describe a build, test, or runtime behavior as verified unless its corresponding local log or automated result has been inspected.

## Status interpretation

A version number identifies a source baseline. It does not by itself certify that all features are complete or runtime-verified. Refer to test logs and the relevant engineering documentation for validation status.
