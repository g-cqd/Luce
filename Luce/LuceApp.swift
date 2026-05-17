//
//  LuceApp.swift
//  Luce
//
//  Created by Guillaume Coquard on 24.03.26.
//

import AppIntents
import Dependence
import DependenceAppIntents
import SwiftUI

@main
struct LuceApp: App {
    /// Single `Router` instance for the whole app.
    ///
    /// Installed into the
    /// environment so every view reads it via `@Environment(Router.self)`,
    /// and registered with `AppDependencyManager` so App Intents reach the
    /// same instance via `@Dependency var router: Router`.
    /// See `Luce/Navigation/Router.swift` and `Luce/Intents/`.
    @State private var router: Router

    init() {
        let router = Router()
        let presetService = PresetService()

        // One source of truth, two containers, one bridge.
        //
        // * `prepareDependencies` is Dependence's composition root —
        //   editor, sheets, presenters resolve `@Dependency(\.presetService)`.
        // * `AppDependencyManager.bridge(\.presetService)` republishes the
        //   prepared value to App Intents on each access through Apple's
        //   `AppDependency`. The bridge resolves through
        //   `DependencyValues.current` so Siri / Shortcuts always see the
        //   same instance the in-app UI uses — no manual double-registration
        //   to drift out of sync.
        //
        // `Router` is `@MainActor @Observable`, not `Sendable`, so it cannot
        // ride through `DependencyValues` (which stores `Sendable` values).
        // It is registered directly on `AppDependencyManager` and held in
        // `@State` for the SwiftUI environment. App Intents `perform()`
        // hops onto `@MainActor` before touching it.
        AppDependencyManager.shared.add(dependency: router)
        prepareDependencies {
            $0.presetService = presetService
        }
        AppDependencyManager.shared.bridge(\.presetService)

        self._router = State(initialValue: router)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(router)
                .preferredColorScheme(.dark)
                .trackDisplayCornerRadius()
                .trackPlatformCapabilities()
                // Custom-scheme deep links (`luce://editor/...`). The scheme
                // itself is declared in Info.plist via
                // `INFOPLIST_KEY_CFBundleURLTypes` on the Luce target.
                .onOpenURL { url in
                    DeepLink.resolve(url)?(router)
                }
                // Universal Links (`https://luce.app/editor/...`). Phase 6
                // activates this path with AASA + entitlement; the parser
                // already recognises the grammar today.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    guard let url = activity.webpageURL else { return }
                    DeepLink.resolve(url)?(router)
                }
        }
    }
}
