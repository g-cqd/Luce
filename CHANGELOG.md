# Changelog

All notable changes to `Luce` are documented here.

## Unreleased

### Added
- Transferred repository from `Aemi-Studio/Luce` to `g-cqd/Luce` (public) and registered in `AemiFamily`.
- `CheckedFloatCast` finiteness- and bounds-guarded float-to-Int utility protecting DNG, RAW, frame, histogram, and UI conversion boundaries.
- Repository governance & engineering docs (`README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, `THREAT_MODEL.md`, `Docs/Research/bsota_luce.md`, `.swift-version`).

### Changed
- Migrated Xcode package graph from read-only mirror `Aemi-Studio/aemi` and `Aemi-Studio/dependence` branch to canonical SemVer releases `g-cqd/Aemi` (`>= 0.1.16`, `AemiKernel`/`AemiRuntime`/`AemiTestKit`) and `g-cqd/Dependence` (`>= 2.0.2`).
- Fixed all 36 `fcheck` findings (9 `UInt128` shift errors, 5 actor-reentrancy bugs across `HQPreviewRenderer`/`PresetsPresenter`/`PhotoEditPresetStore`/`DepthSource`, 1 `ProcessingCoordinator` depth-generation lock-gap bug, and 21 unguarded float-to-Int casts).
- Gated 26 preview-only helpers, fixtures, and `UserCustom*Style` preview types behind `#if DEBUG` so they no longer ship in Release binaries.
- Hardened `MemoryDiagnosticsTests` to read `LUCE_TEST_DNG` instead of a hardcoded local username path.

### Removed
- Removed external `pointfreeco/swift-concurrency-extras` dependency (replaced its single `LockIsolated` usage with stdlib `Synchronization.Mutex`).
- Deleted unreachable dead files (`Theme.swift`, `EditFixtures.swift`, `JointBilateralUpsample.swift`, `JointBilateral.metal`, `AdjustmentFieldFocus.swift`, `UI/Styles/_Template/`, `TemperatureParams`, unused `ImageDocument.loadFromData`).
- Untracked personal Xcode `xcuserdata` (`xcschememanagement.plist`).
