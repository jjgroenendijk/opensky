import Foundation
import OpenSkyFormatsTesting
@testable import OpenSkyRenderCore
import Testing

struct TimeOfDaySettingsTests {
    private func makeDefaults() throws -> UserDefaults {
        try #require(ScratchDefaults())
    }

    @Test
    func clearOverrideRestoresFallback() throws {
        let defaults = try makeDefaults()
        TimeOfDaySettings.store(7, to: defaults)
        TimeOfDaySettings.clearOverride(from: defaults)
        #expect(defaults.object(forKey: TimeOfDaySettings.defaultsKey) == nil)
        #expect(TimeOfDaySettings.load(from: defaults) == TimeOfDaySettings.fallback)
    }
}
