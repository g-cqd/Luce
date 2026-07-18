import Foundation
import Testing

@testable import Luce

@Suite("App settings")
struct AppSettingsTests {
    @Test func forceNativeRAWEngineDefaultsOffAndPersists() throws {
        let suiteName = "AppSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppSettings(defaults: defaults)
        #expect(initial.forceNativeRAWEngine == false)

        initial.forceNativeRAWEngine = true

        let restored = AppSettings(defaults: defaults)
        #expect(restored.forceNativeRAWEngine)
    }
}
