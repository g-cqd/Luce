# 2026-04-11 Claude Continuation Index

## Objective

This is the shortest path for another agent to regain context and continue work safely.

## Current State

- Worktree status at handoff: clean
- Latest implementation checkpoint: `5bdd73e` (`test: stabilize gallery persistence timing`)
- Prior investigation rollout: fully implemented
- Compiler mode: Swift 6
- Concurrency mode: `SWIFT_STRICT_CONCURRENCY = complete`

## Read Order

1. [Implementation Handoff](./2026-04-11-Implementation-Handoff.md)
   - Current implementation state, verification status, main code anchors, and checkpoint chain.
2. [Investigation Review and Rollout Plan](../Plans/2026-04-11-Investigation-Review-and-Rollout-Plan.md)
   - The rationale and ordered staging that drove the implementation.
3. Investigation inputs:
   - [MainActor Offloading Audit](../Investigations/MainActor-Offloading-Audit.md)
   - [MainActor Offloading and Observation Investigation](../Investigations/MainActor-Offloading-and-Observation-Investigation.md)
   - [Observation Rationalization Audit](../Investigations/Observation-Rationalization-Audit.md)
   - [Product Architecture Requirements Refinement](../Investigations/Product-Architecture-Requirements-Refinement.md)
4. Background archives if needed:
   - [CODEX Review](../Archives/CODEX_REVIEW.md)
   - [Knowledge Base](../Archives/KNOWLEDGE_BASE.md)
   - [DNG/XMP Architecture Research](../Archives/DNG-XMP-Architecture-Research.md)
   - [Shader Review](../Archives/SHADER_REVIEW.md)

## Most Important Code Files

If time is limited, start here:

- `Prometheus/Views/EditorViewModel.swift`
- `Prometheus/Models/PhotoModels.swift`
- `Prometheus/Models/PhotoEditStore.swift`
- `Prometheus/Models/PhotoEditTransfer.swift`
- `Prometheus/Models/PhotoEditPresetStore.swift`
- `Prometheus/Views/EditorInspectorView.swift`
- `Prometheus/Processing/ImagePipeline.swift`
- `Prometheus/Processing/Shaders/Adjustments.metal`

## Verification Commands

Rebuild:

```sh
xcodebuild clean build-for-testing \
  -project Prometheus.xcodeproj \
  -scheme Prometheus \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Re-run the later-stage suite:

```sh
xcodebuild test-without-building \
  -project Prometheus.xcodeproj \
  -scheme Prometheus \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:PrometheusTests/PhotoEditStoreTests \
  -only-testing:PrometheusTests/PhotoEditPresetStoreTests \
  -only-testing:PrometheusTests/PhotoEditTransferTests \
  -only-testing:PrometheusTests/EditorViewModelHistoryTests \
  -only-testing:PrometheusTests/EditorViewModelGalleryTests \
  -only-testing:PrometheusTests/PhotoModelsTests
```

## What Is Already Done

The completed rollout includes:

- public replacement for display corner radius handling
- explicit UI isolation cleanup
- import/export offloading
- asynchronous processing completion instead of blocking waits
- `Observations` adoption and explicit edit routing
- domain model introduction (`PhotoAsset`, `PhotoCapabilities`, `PhotoEdit`)
- global color controls (`tint`, `saturation`, `vibrance`)
- metadata inspector and capability presentation
- undo/redo integration
- per-photo persisted edits
- gallery/carousel switching
- presets plus copy/paste edits
- Swift 6 + strict concurrency migration

## Notes For Continuation

- Do not assume there is an unfinished migration stage from the April 11 rollout. The plan is complete.
- If the user asks for follow-on work, treat it as a new scoped change set and make a new staged plan rather than extending the old one implicitly.
- The gallery persistence test intentionally includes waits because persistence is debounced in the editor flow. That timing change was validated and committed in `5bdd73e`.
- If a future change touches persistence or gallery switching semantics, start by rereading:
  - `Prometheus/Views/EditorViewModel.swift`
  - `Prometheus/Models/PhotoEditStore.swift`
  - `PrometheusTests/EditorViewModelGalleryTests.swift`

## Commit Reference

The final portion of the rollout is:

- `c4e47cc` `refactor: introduce photo edit and asset domain models`
- `b062af1` `chore: adopt xcode 26.4 project defaults`
- `e30c016` `refactor: add global color adjustment controls`
- `3e0f256` `feat: add metadata inspector and capability presentation`
- `897f76b` `feat: wire edit history into the editor flow`
- `e7fc3e8` `feat: persist edits per photo`
- `44939cd` `feat: add gallery and carousel workflows`
- `de0bfbe` `feat: add presets and edit transfer`
- `06a550f` `chore: enable strict concurrency and migrate to swift 6`
- `5bdd73e` `test: stabilize gallery persistence timing`
