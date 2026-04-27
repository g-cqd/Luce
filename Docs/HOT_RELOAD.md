# Hot Reload

This project uses [Inject](https://github.com/krzysztofzablocki/Inject) by Krzysztof Zablocki for SwiftUI hot reload during development.

## Why Inject

Of the three candidates evaluated (`krzysztofzablocki/Inject`, `johnno1962/HotReloading`, `banjun/SwiftHotReload`), Inject was chosen because:

- Author track record (Sourcery, SwiftGen, LifetimeTracker).
- Cleanest SwiftUI API (`@ObserveInjection` + `.enableInjection()`).
- Most adopted (~9.5k stars), actively maintained, no-op in release builds.
- Decouples the developer-facing API from the underlying runtime — the runtime is provided by InjectionIII.app.

## What's already wired

- `Inject` SPM dependency (≥ 1.5.0) on the **Luce** target — `Luce.xcodeproj/project.pbxproj`.
- `OTHER_LDFLAGS = -Xlinker -interposable` on the **Debug** config of the Luce target. Required so Inject can swap method implementations at runtime. **Debug only** — never enable for Release.
- `ContentView` uses `@ObserveInjection` + `.enableInjection()` behind `#if DEBUG`. Any view rebuilt by `ContentView`'s body (which is the entire app) reloads on save.

## One-time setup on a fresh machine

1. Install **InjectionIII** from the Mac App Store (free) — https://apps.apple.com/app/injectioniii/id1380446739.
   Alternatively download the prebuilt `.app` from https://github.com/johnno1962/InjectionIII/releases.
2. Launch InjectionIII once. The icon appears in the menu bar.
3. From its menu bar icon, choose **Open Project…** and select this repo's root (or `Luce.xcodeproj`).
4. Make sure these toggles in InjectionIII are on:
   - **File Watcher** (default on)
   - **Vaccine** (optional, helps SwiftUI views re-render after injection)

## Using it

1. Open InjectionIII (menu bar) and confirm it's watching this project.
2. Build & Run the **Luce** scheme on the iOS Simulator (Debug).
3. On launch you should see a console log similar to:
   ```
   💉 InjectionIII connected /Users/.../Luce.xcodeproj
   ```
4. Edit any SwiftUI view file under `Luce/`, save (⌘S). Within ~1 s the simulator UI updates without a rebuild.

## Adding hot reload to a new view

Inject is already enabled at the `ContentView` level, so most edits Just Work. If you find a screen that doesn't refresh on save (typically because it's hosted outside the main hierarchy — e.g. presented sheet root, separate scene), add the same two lines:

```swift
#if DEBUG
import Inject
#endif

struct MyScreen: View {
    #if DEBUG
    @ObserveInjection private var inject
    #endif

    var body: some View {
        // ...
        #if DEBUG
        .enableInjection()
        #endif
    }
}
```

## Troubleshooting

- **No 💉 log on launch** → InjectionIII isn't running, or it's pointing at a different project. Re-select the project from the menu bar app.
- **Edits don't reload** → confirm you're running a **Debug** Simulator build (interposable is Debug-only). Device builds are not supported by InjectionIII out of the box without extra setup.
- **`Undefined symbol: ___INJECTION_BUNDLE_PATH`** → `OTHER_LDFLAGS` lost the interposable flag. Restore `-Xlinker -interposable` on the Luce Debug config.
- **State resets on reload** → expected. Inject re-evaluates `body`; `@State` on a host whose identity is unchanged is preserved, but a fully replaced view tree resets state. Move state up the tree if you need it preserved across edits.
- **Release builds** → `Inject` is a no-op, but it is still linked. The current setup gates the calls behind `#if DEBUG` so the import + symbols disappear from Release. Verify with `nm -gU Luce.app/Luce | grep -i inject` if you want to be sure.

## Why not the other two

- **HotReloading** (`johnno1962/HotReloading`): bundles the runtime as an SPM dep instead of relying on the InjectionIII menu-bar app. Powerful, but a larger surface area to maintain in-tree, and the API is older (no first-class `@ObserveInjection`). Worth reconsidering only if you need device hot reload or want to remove the InjectionIII app dependency.
- **SwiftHotReload** (`banjun/SwiftHotReload`): smaller community, less proven. Avoid unless the others stop working.
