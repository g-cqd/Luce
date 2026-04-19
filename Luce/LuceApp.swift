//
//  LuceApp.swift
//  Luce
//
//  Created by Guillaume Coquard on 24.03.26.
//

import SwiftUI

@main
struct LuceApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .trackDisplayCornerRadius()
                .trackPlatformCapabilities()
        }
    }
}
