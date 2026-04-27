//
//  LuceApp.swift
//  Luce
//
//  Created by Guillaume Coquard on 24.03.26.
//

import AppIntents
import SwiftUI

@main
struct LuceApp: App {

    /// Single `Router` instance for the whole app. Installed into the
    /// environment so every view reads it via `@Environment(Router.self)`,
    /// and registered with `AppDependencyManager` so App Intents reach the
    /// same instance via `@Dependency var router: Router`.
    /// See `Luce/Navigation/Router.swift` and `Luce/Intents/`.
    @State private var router: Router

    init() {
        let router = Router()
        let presetService = PresetService()

        // Single registration point. Every App Intent that touches navigation
        // or preset data reads from this manager — no static singletons, no
        // dual ownership. Re-running `add(dependency:)` for the same type
        // overwrites, which keeps tests simple.
        AppDependencyManager.shared.add(dependency: router)
        AppDependencyManager.shared.add(dependency: presetService as any PresetServicing)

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
