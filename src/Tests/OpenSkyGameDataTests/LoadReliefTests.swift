// The steps that lower the load of a hot phone.

import Foundation
import OpenSkyGameData
import Testing

@MainActor
struct LoadReliefTests {
    private func store(_ values: [PlayerSettingID: Double]) -> PlayerSettingsStore {
        let store = PlayerSettingsStore(persistence: nil)
        for (id, value) in values {
            store.set(id, to: value)
        }
        return store
    }

    @Test func theStepFollowsTheHeatAndTheLowPowerMode() {
        let heats: [ProcessInfo.ThermalState] = [.nominal, .fair, .serious, .critical]
        let cool = heats.map { LoadRelief(heat: $0, savesPower: false) }
        let saving = heats.map { LoadRelief(heat: $0, savesPower: true) }
        #expect(cool == [.none, .light, .medium, .strong])
        #expect(saving == [.light, .light, .medium, .strong])
    }

    @Test func eachStepDrawsLessThanTheOneBefore() {
        let saved = store([.shadowDistance: 8000, .renderScale: 0, .waterDepth: 1])
        let steps = LoadRelief.allCases.map { $0.settings(from: saved) }
        #expect(steps.map { $0.value(.shadowDistance) } == [8000, 2000, 1200, 600])
        #expect(steps.map { $0.value(.renderScale) } == [0, 3, 1, 1])
        #expect(steps.map { $0.bool(.waterDepth) } == [true, true, false, false])
        #expect(saved.value(.shadowDistance) == 8000)
    }

    @Test func aLimitNeverRaisesWhatThePlayerChose() {
        let saved = store([.shadowDistance: 300, .renderScale: 1, .waterDepth: 0])
        for step in LoadRelief.allCases {
            let settings = step.settings(from: saved)
            #expect(settings.value(.shadowDistance) == 300)
            #expect(settings.value(.renderScale) == 1)
            #expect(!settings.bool(.waterDepth))
        }
    }

    @Test func theFrameRateIsCappedFromTheFirstStep() {
        #expect(LoadRelief.allCases.map { $0.frameRateCap(0) } == [0, 30, 30, 20])
        #expect(LoadRelief.allCases.map { $0.frameRateCap(60) } == [60, 30, 30, 20])
    }
}
