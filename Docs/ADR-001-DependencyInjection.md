# ADR-001 — Dependency Injection

- **Status**: Accepted
- **Date**: 2026-04-27
- **Deciders**: Luce engineering
- **Supersedes**: n/a
- **Superseded by**: n/a

## Decision

Adopt **`swift-dependencies`** (Point-Free, 1.11+) as the primary mechanism for
injecting cross-cutting **services** in the Luce codebase. Continue to use
`@Environment` for SwiftUI **UI state and styles** (the existing fleet pattern
under `Luce/Styles/` plus `Router`), and continue to use Apple's
`AppDependencyManager` for **App Intents** registration in `LuceApp.init`.

Concretely:

- Service-shaped collaborators (`PhotoImportClient`, `ExportService`,
  `PresetService`, …) are exposed as `KeyPath<DependencyValues, T>` and read
  from the ambient `DependencyValues` container via `@Dependency(\.x)`.
- Each service ships three canonical implementations:
  `liveValue` / `previewValue` / `testValue`.
- `testValue` defaults to `.unimplemented` so any test that touches a
  dependency it has not explicitly stubbed fails loudly.

## Context

Today the codebase mixes four DI styles, applied inconsistently:

1. **`@Environment` for SwiftUI styles + `Router`** — Apple-canonical, working
   well, no friction. Keep.
2. **Default-value constructor injection** on `EditorPresenter`,
   `HQViewportController`, `ImagePipeline`, `ProcessingCoordinator`. Works
   today but the wiring is implicit, the substitutability story is fragile,
   and previews/tests pay the cost of constructing every default.
3. **Static singletons** — `MetalContext.shared`, `AppSettings.shared`,
   `EditorPresenter.copiedEditTransfer` (private static var). These will not
   survive Swift 6 strict concurrency at scale and are untestable in parallel.
4. **Enum-of-statics services** — `PhotoImportService` (4 nonisolated static
   methods) and `ImageExporter` are functionally singletons with no
   substitution seam.

Swift 6.2 introduces structural answers we did not previously have:
`@TaskLocal`-backed value containers, `sending`/`Sendable` boundaries that
make value-typed services safe to pass across actors, and Swift Testing's
parallel-by-default execution that punishes process-global state.

Two independent research notes (`/Users/gc/Downloads/Docs/artifact_{1,2}.md`)
converge on the same target: key-path-keyed value containers backed by
`@TaskLocal`, struct-of-closures (witness) services, and the
`liveValue`/`previewValue`/`testValue` trichotomy. `swift-dependencies`
already implements this architecture, is Swift 6 / Swift Testing native,
and is in continuous use across the Point-Free ecosystem.

## Consequences

### Positive

- **Testability** — `withDependencies { $0.x = stub } operation: { ... }`
  scopes overrides per-test under Swift Testing's parallel runner without
  process-global mutation.
- **Previews** — `previewValue` lets `#Preview` mounts use deterministic,
  off-disk fakes without Photos/Metal permissions and without ad-hoc
  fixture wiring through 4 init parameters.
- **Compile-time safety for missing wiring** — `testValue = .unimplemented`
  surfaces accidental dependency reach the moment a test runs, rather than
  on QA two weeks later.
- **One pattern to teach** — replaces three of the four current DI styles.

### Negative

- New SPM dependency tree (`swift-dependencies` pulls
  `combine-schedulers`, `swift-clocks`, `swift-concurrency-extras`,
  `swift-identified-collections`, `xctest-dynamic-overlay`). Cold-build
  cost ~1.5 s on the reference machine, none of these adopt SwiftSyntax.
- `@Dependency` reads do not participate in `@Observable` tracking; every
  use inside an `@Observable` class **must** be annotated
  `@ObservationIgnored` (precedent: `Luce/Models/EditParameters.swift`).
- A test that forgets to override a touched dependency will crash with an
  `unimplemented` trap rather than silently using the live impl. This is
  the design — but it is a behavior change for new contributors.

## Rejected alternatives

| Alternative | Why rejected |
|---|---|
| **Factory** (Michael Long) | No `previewValue`/`testValue` trichotomy. Encourages container-as-singleton, which we are explicitly trying to leave behind. |
| **SafeDI** (Dropbox) | SwiftSyntax build-time tax + whole-program-analysis lock-in. Compile-time safety guarantees are real but the cost-vs-benefit doesn't pencil at our module count. Re-evaluate at >50 SPM modules. |
| **Swinject** | Runtime resolution + runtime crashes when graph is incomplete. Not parallel-safe under Swift Testing. |
| **Needle** (Uber) | CLI codegen step; abandoned by upstream in 2024. |
| **Pure manual init DI** | Works today, but `MetalContext.shared` and `AppSettings.shared` need a structural answer, not a discipline answer. Manual DI also forces every preview to wire 8+ collaborators. |
| **Build our own** | Both research artifacts (D1, D2) explicitly recommend against custom DI under ~100 modules. The Point-Free implementation is small (~1500 LoC) and battle-tested. |

## Conventions (enforced)

1. **Cross-cutting services** live behind a `KeyPath<DependencyValues, T>`.
   **Single-instance UI state** (`Router`, theme, design tokens) keeps
   `@Environment`.
2. Services are `Sendable struct`s of `@Sendable` closures (witness pattern),
   with `static let live`, `static let preview`, `static let unimplemented`.
3. `testValue` defaults to `.unimplemented`. Every test must explicitly
   override what it touches.
4. `@Dependency` property wrappers inside `@Observable` classes are
   annotated `@ObservationIgnored`.
5. Composition root (live wiring) stays in `Luce/LuceApp.swift`. No
   "god container" file.
6. New code must not introduce `static var shared` for service-shaped types.
   Convention enforced in code review; SwiftLint rule deferred until drift
   is observed.

## Out of scope

- Eliminating `MetalContext.shared`, `AppSettings.shared`,
  `EditorPresenter.copiedEditTransfer` — Phase 2.
- Migrating `ExportService` and `PresetService` from constructor injection
  to `@Dependency` — Phase 3/4.
- SPM module split (`Domain` interface vs `DomainLive` impl) — Phase 6.
- Adopting the `@DependencyClient` macro — Phase 7.

## References

- Research notes: `/Users/gc/Downloads/Docs/artifact_1.md`,
  `/Users/gc/Downloads/Docs/artifact_2.md`
- Library: <https://github.com/pointfreeco/swift-dependencies> (1.12.0 pinned)
- Pilot PR: Phase 0 + Phase 1 — `PhotoImportService` → `PhotoImportClient`
