// A blend's root travel: each clip's travel read where its own speed has taken it by the
// time the slowest clip ends (docs/skyrim/world/dragon-landing.md#approach-clips).

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct IdleBlendedTravelTests {
    private static func motion(seconds: Float, to end: SIMD3<Float>) -> AnimationRootMotion {
        AnimationRootMotion(
            duration: seconds,
            translations: [AnimationRootMotion.TranslationKey(time: seconds, offset: end)],
            rotations: []
        )
    }

    @Test func theBlendLastsAsLongAsItsSlowestClip() throws {
        let straight = BehaviorWeightedClip(
            generatorName: "Straight", weight: 0.5, playbackSpeed: 1, mirrored: false
        )
        let left = BehaviorWeightedClip(
            generatorName: "Left", weight: 0.5, playbackSpeed: 2, mirrored: true
        )
        let blended = try #require(IdlePlaybackResolver.blend([
            (straight, Self.motion(seconds: 2, to: SIMD3(0, 1000, -1000))),
            (left, Self.motion(seconds: 2, to: SIMD3(400, 0, -2000)))
        ]))
        #expect(blended.seconds == 2)
        #expect(blended.travel == SIMD3(-200, 500, -1500))
    }

    @Test func aFasterClipHasEndedWhenTheSlowOneStillPlays() throws {
        let fast = BehaviorWeightedClip(
            generatorName: "Fast", weight: 1, playbackSpeed: 4, mirrored: false
        )
        let slow = BehaviorWeightedClip(
            generatorName: "Slow", weight: 0, playbackSpeed: 0, mirrored: false
        )
        let blended = try #require(IdlePlaybackResolver.blend([
            (fast, Self.motion(seconds: 2, to: SIMD3(0, 800, 0))),
            (slow, Self.motion(seconds: 3, to: SIMD3(0, 9000, 0)))
        ]))
        #expect(blended.seconds == 3)
        #expect(blended.travel == SIMD3(0, 800, 0))
    }

    @Test func noClipsGiveNoTravel() {
        #expect(IdlePlaybackResolver.blend([]) == nil)
    }

    @Test func aPlanKeyTellsItsVariablesApart() throws {
        let idle = try IdleAnimation(record: ESMFixture.record("IDLE", formID: 1, fields: []))
        let record = ResolvedRecord(
            id: ResolvedFormID(plugin: "Test.esm", objectID: 1), record: idle,
            sourcePlugin: "Test.esm"
        )
        let ahead = IdlePlanKey(record, variables: ["TweenEntryDirection": 0])
        let turned = IdlePlanKey(record, variables: ["TweenEntryDirection": 0.25])
        #expect(ahead != turned)
        #expect(Set([ahead, turned, IdlePlanKey(record, variables: ["TweenEntryDirection": 0])])
            .count == 2)
    }

    /// A graph the install lacks blends nothing, so the plan keeps no blended travel.
    @Test @MainActor func aPlanAskedWithVariablesLooksForItsBlendedTravel() throws {
        let idle = try IdleAnimation(record: ESMFixture.record("IDLE", formID: 1, fields: [
            ("DNAM", ESMFixture.zstring("Actors\\Dragon\\Behaviors\\Flight.hkx")),
            ("ENAM", ESMFixture.zstring("FlyStopHasty"))
        ]))
        let record = ResolvedRecord(
            id: ResolvedFormID(plugin: "Test.esm", objectID: 1), record: idle,
            sourcePlugin: "Test.esm"
        )
        let load = IdlePlaybackResolver.planLoad(
            files: InMemoryFileSource(), animatedObjects: IdleStore(plugins: []).animatedObjects
        )
        let plan = try load(IdlePlanKey(record, variables: ["TweenEntryDirection": 0]))
        #expect(plan.event == "FlyStopHasty")
        #expect(plan.path == .none(.eventNotInGraph))
        #expect(plan.blendedTravel == nil)
    }

    @Test func aRootMotionGivesItsTravelAtTheEnd() {
        let travel = IdleClipTravel(Self.motion(seconds: 1.5, to: SIMD3(0, 2048, -2048)))
        #expect(travel.travel == SIMD3(0, 2048, -2048) && travel.seconds == 1.5)
        // One straight key: the last 1/30 s moves at the clip's even flat speed.
        #expect(abs(travel.endSpeed - 2048 / 1.5) < 0.01)
    }
}
