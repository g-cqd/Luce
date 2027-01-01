# Working in `Luce`

Native Swift 6 & Metal RAW photo editor (`g-cqd/Luce`) built on `g-cqd/Aemi` (`AemiKernel`, `AemiRuntime`, `AemiTestKit`) and `g-cqd/Dependence`.

## Engineering principles

- **Strict static safety:** Maintain **0 findings** in `arcleak analyze Luce --no-cache` and `fcheck check Luce` (use `CheckedFloatCast` for all float-to-Int conversions, re-check actor/lock invariants across `await`, and use `UInt128(1) &<< n` for 128-bit masks).
- **Zero preview bloat in Release:** Keep all `#Preview` helpers, fixtures, and `UserCustom*Style` preview types gated under `#if DEBUG`.
- **Canonical family packages:** Depend only on canonical `g-cqd/Aemi` and `g-cqd/Dependence` SemVer tags — never mirrors (`Aemi-Studio/*`) or `swift-concurrency-extras`.
- **Deterministic tests:** Inject `TestClock` and `TaskProviderSpy` from `AemiTestKit` (zero real sleeps in unit tests); never hardcode `/Users/<name>` paths in tests or scripts.
- **Formatting:** Enforce `swift format lint --strict --recursive --configuration .swift-format Luce LuceTests`.

## Commands

```sh
xcodebuild build-for-testing -project Luce.xcodeproj -scheme Luce -destination 'generic/platform=iOS' -skipMacroValidation CODE_SIGNING_ALLOWED=NO
xcrun swift format lint --strict --recursive --configuration .swift-format Luce LuceTests
arcleak analyze Luce --no-cache
fcheck check Luce
```
