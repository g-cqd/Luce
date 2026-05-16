# ADR-001 — Dependency Injection

- **Status**: Accepted (revised 2026-05-16)
- **Date**: 2026-04-27 (initial), 2026-05-16 (revised)
- **Deciders**: Luce engineering
- **Supersedes**: n/a
- **Superseded by**: n/a

## Decision

Adopt **[Aemi-Studio/dependence](https://github.com/Aemi-Studio/dependence)**
(branch `main`, currently pinned to `4b4d4588`) as the primary mechanism for
injecting cross-cutting **services** in the Luce codebase. Continue to use
`@Environment` for SwiftUI **UI state and styles** (the existing fleet pattern
under `Luce/UI/Styles/` plus `Router`), and use the
`DependenceAppIntents.bridge(_:)` extension on `AppDependencyManager` to
republish prepared values to App Intents.

Concretely:

- Service-shaped collaborators (`PhotoImportClient`, `ExportService`,
  `PresetService`, `AppSettings`, `PhotoEditClipboard`, `MetalContext`) are
  exposed as `KeyPath<DependencyValues, T>` via `@DependencyEntry` in
  `Luce/Domain/Dependencies/DependencyValues+Entries.swift` and read from the
  ambient container via `@Dependency(\.x)`.
- Each entry declares `liveValue` (the production wiring) and, where useful,
  `previewValue` (off-disk, off-Metal fake) and `testValue` (fail-on-call
  sentinel via `xctest-dynamic-overlay`).
- `testValue` defaults to `.unimplemented` so any test that touches a
  dependency it has not explicitly stubbed fails loudly.
- App Intents resolve through the same container via
  `AppDependencyManager.shared.bridge(\.x)` — see `LuceApp.init` for the
  wiring of `\.presetService`. `Router`, which is `@MainActor @Observable`
  and not `Sendable`, is registered directly via
  `AppDependencyManager.shared.add(dependency:)` because the bridge's
  signature constrains `Value: Sendable`.

## Context

Before this work the codebase mixed four DI styles, applied inconsistently:

1. **`@Environment` for SwiftUI styles + `Router`** — Apple-canonical,
   working well. Kept.
2. **Default-value constructor injection** on `EditorPresenter`,
   `HQViewportController`, `ImagePipeline`, `ProcessingCoordinator`.
   Substitutability was fragile; previews paid for constructing every
   default.
3. **Static singletons** — `MetalContext.shared`, `AppSettings.shared`,
   `EditorPresenter.copiedEditTransfer` (private static var). Hostile to
   Swift 6 strict concurrency and to parallel Swift Testing.
4. **Enum-of-statics services** — `PhotoImportService`, `ImageExporter`,
   functionally singletons with no substitution seam.

Swift 6.2 made `@TaskLocal`-backed value containers practical, gave us
`sending`/`Sendable` for safe cross-actor value flow, and (via Swift Testing)
introduced parallel-by-default execution that punishes process-global state.
Independent research notes converged on the same target: key-path-keyed value
containers backed by `@TaskLocal`, struct-of-closures (witness) services,
and the `liveValue` / `previewValue` / `testValue` trichotomy.

The first migration adopted Point-Free's `swift-dependencies` (Phases 0–1).
A subsequent revision (commits `e8be1a9` → `2bba99c` → `d551cd2`, 2026-05)
swapped that pin for `Aemi-Studio/dependence`. Both libraries implement the
same architectural shape; we kept the conventions and the overall layout
intact and only swapped the imports + entry-declaration syntax.

### Why `Aemi-Studio/dependence` over `swift-dependencies`

- **Smaller transitive graph**. `dependence` pulls `swift-concurrency-extras`,
  `swift-custom-dump`, and `xctest-dynamic-overlay`. `swift-dependencies`
  additionally brought `combine-schedulers`, `swift-clocks`, and
  `swift-identified-collections`. None of those were used by the app, so
  the cold-build cost shrank.
- **First-class App Intents bridge** (`DependenceAppIntents.bridge(_:)`)
  that resolves through `DependencyValues.current` on each access — no
  manual double-registration on `AppDependencyManager`.
- **`@DependencyEntry` macro** that condenses the three-witness declaration
  into a single property, removing the per-key `*+DependencyKey.swift`
  ceremony.
- **`@Dependencies(\.k1, \.k2)` macro** on an `@Observable` class
  auto-synthesises the per-dependency `@ObservationIgnored @Dependency(\.k)
  private var k` declarations — used today on `EditorPresenter`.

`swift-dependencies` remains a fine, broadly-deployed library; the swap was
an ergonomic improvement, not a correctness fix.

## Consequences

### Positive

- **Testability** — `withDependencies { $0.x = stub } operation: { ... }`
  scopes overrides per-test under Swift Testing's parallel runner without
  process-global mutation.
- **Previews** — `previewValue` lets `#Preview` mounts use deterministic,
  off-disk fakes without Photos/Metal permissions and without ad-hoc
  fixture wiring through 4 init parameters.
- **Single composition root** — `LuceApp.init` calls `prepareDependencies`
  once for in-app readers and `AppDependencyManager.shared.bridge(\.x)`
  once per service that App Intents also need. The bridge resolves via
  `DependencyValues.current` on each access, so re-preparing in
  development hot-paths does not drift the two containers.
- **Compile-time safety for missing wiring** — `testValue = .unimplemented`
  surfaces accidental dependency reach the moment a test runs.

### Negative

- New SPM dependency tree (`dependence`, `swift-concurrency-extras`,
  `swift-custom-dump`, `xctest-dynamic-overlay`, plus the `swift-syntax`
  build dependency from the `@DependencyEntry` / `@Dependencies` macros).
  Cold-build cost is dominated by `swift-syntax`.
- `@Dependency` reads do not participate in `@Observable` tracking; every
  use inside an `@Observable` class **must** be `@ObservationIgnored`
  (the `@Dependencies` macro emits this automatically; manual `@Dependency`
  declarations must add it — precedent in `Luce/Domain/EditorSession.swift`).
- A test that forgets to override a touched dependency will crash with an
  `unimplemented` trap rather than silently using the live impl.

## Rejected alternatives

| Alternative | Why rejected |
|---|---|
| **`pointfreeco/swift-dependencies`** | Functionally equivalent to `dependence`, but a heavier transitive graph and no built-in App Intents bridge. Picked first, then swapped after the bridge ergonomics tipped the comparison. |
| **Factory** (Michael Long) | No `previewValue`/`testValue` trichotomy. Encourages container-as-singleton, which we are explicitly trying to leave behind. |
| **SafeDI** (Dropbox) | SwiftSyntax build-time tax plus whole-program-analysis lock-in. Re-evaluate at >50 SPM modules. |
| **Swinject** | Runtime resolution + runtime crashes when graph is incomplete. Not parallel-safe under Swift Testing. |
| **Needle** (Uber) | CLI codegen step; abandoned by upstream in 2024. |
| **Pure manual init DI** | Works today, but `MetalContext.shared` and `AppSettings.shared` needed a structural answer, not a discipline answer. Manual DI also forces every preview to wire 8+ collaborators. |
| **Build our own** | Both research artifacts (D1, D2) explicitly recommend against custom DI under ~100 modules. |

## Conventions (enforced)

1. **Cross-cutting services** live behind a `KeyPath<DependencyValues, T>`.
   **Single-instance UI state** (`Router`, theme, design tokens) keeps
   `@Environment`.
2. Services are `Sendable struct`s of `@Sendable` closures (witness pattern)
   where possible, or `final class` conformers to a `Sendable` protocol when
   the implementation owns mutable state behind an actor (precedent:
   `PresetService` wraps `PhotoEditPresetStore`).
3. `testValue` defaults to `.unimplemented` (see
   `Luce/UI/Previews/Fixtures/FakeServices.swift`). Every test must
   explicitly override what it touches.
4. `@Dependency` property wrappers inside `@Observable` classes are annotated
   `@ObservationIgnored`. The `@Dependencies(\.k1, \.k2)` macro does this
   for you — prefer the macro over hand-rolled declarations.
5. Composition root (live wiring + App Intents bridges) stays in
   `Luce/LuceApp.swift`. No "god container" file.
6. New code must not introduce `static var shared` for service-shaped types.
   Enforced in code review; SwiftLint rule deferred until drift is observed.

## Wiring reference

```swift
// 1. Declare the entry. One file: Luce/Domain/Dependencies/DependencyValues+Entries.swift
extension DependencyValues {
    @DependencyEntry(
        preview: FakeServices.FakePresetService(),
        test: FakeServices.UnimplementedPresetService()
    )
    nonisolated var presetService: any PresetServicing = PresetService()
}

// 2. Read at point of use.
@Observable
@Dependencies(\.presetService, \.photoImport)
final class EditorPresenter { /* presetService / photoImport synthesised */ }

// 3. Bridge to App Intents at LuceApp.init.
prepareDependencies { $0.presetService = PresetService() }
AppDependencyManager.shared.bridge(\.presetService)

// 4. Non-Sendable values (Router) — direct registration.
AppDependencyManager.shared.add(dependency: router)
```

## Out of scope

- SPM module split (`Domain` interface vs `DomainLive` impl) — Phase 6 of
  the original plan; not warranted at current scale.
- Adopting the upstream `@DependencyClient` macro analogue (if/when
  `dependence` adds one).
- Migrating `Router` to a `Sendable` value type so the bridge can serve it
  (would require dropping `@Observable` / `@MainActor` — not worth it).

## References

- Library: <https://github.com/Aemi-Studio/dependence>
- App-Intents bridge: `Sources/DependenceAppIntents/AppDependencyManager+Dependence.swift`
- Entry registrations: `Luce/Domain/Dependencies/DependencyValues+Entries.swift`
- Composition root: `Luce/LuceApp.swift`
- Test linkage guardrail: `LuceTests/Dependencies/DependenciesAvailableTests.swift`
