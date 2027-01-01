# Contributing to Luce

## Requirements

- Xcode 26.3+ / Swift 6.4+ on macOS with the Metal toolchain installed

## Workflow

1. Branch from `main`.
2. Keep changes focused and covered by deterministic Swift Testing tests (`AemiTestKit.TestClock` + `TaskProviderSpy`).
3. Verify formatting, static analyzers, and builds before opening a PR:

```sh
xcrun swift format lint --strict --recursive --configuration .swift-format Luce LuceTests
arcleak analyze Luce --no-cache
fcheck check Luce
xcodebuild build-for-testing -project Luce.xcodeproj -scheme Luce -destination 'generic/platform=iOS' -skipMacroValidation CODE_SIGNING_ALLOWED=NO
```
