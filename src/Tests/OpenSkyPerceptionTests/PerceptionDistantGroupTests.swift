// A group member below the High process level tells its group of a near target
// (docs/skyrim/ai/detection-schedule.md#group-members-below-high).

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import Testing

@MainActor
struct PerceptionDistantGroupTests {
    private static let member = ReferenceKey.generated(1)
    private static let target = ReferenceKey.generated(2)
    private static let place = SIMD3<Float>(500, 0, 0)

    private let world = FakePerceptionWorld()
    private let runtime: PerceptionRuntime

    init() {
        runtime = PerceptionRuntime(settings: .synthetic, world: world)
        world.groups = [PerceptionGroup(id: 4, members: [Self.member], targets: [Self.target])]
    }

    private func watch(distance: Float, isTargetHigh: Bool = false) {
        world.distantPairs = [PerceptionDistantPair(
            pair: DetectionPairKey(observer: Self.member, target: Self.target),
            distance: distance, targetFeet: Self.place, isTargetHigh: isTargetHigh
        )]
    }

    private func run(_ seconds: Float) {
        for _ in 0 ..< Int((seconds / PerceptionRuntime.fixedStepSeconds).rounded()) {
            runtime.advance(by: PerceptionRuntime.fixedStepSeconds * 1.001)
        }
    }

    private var record: CombatTargetRecord {
        runtime.combatRecord(of: Self.target, group: 4)
    }

    @Test func aNearTargetBelowHighHasTheValueOne() {
        watch(distance: 4095)
        run(0.1)
        #expect(record.value == 1)
    }

    @Test func aFarTargetGivesNothing() {
        watch(distance: 4096)
        run(2)
        #expect(record.value == nil)
        #expect(record.phase != .noticed)
    }

    /// The first report comes after half a second, whatever the level of the target.
    @Test func eachSecondANearTargetIsReportedAsSeen() {
        watch(distance: 2000, isTargetHigh: true)
        run(0.3)
        #expect(record.value == nil)
        #expect(!record.wasSeen)
        run(0.4)
        #expect(record.phase == .noticed)
        #expect(record.wasSeen)
        #expect(record.points == 0)
        #expect(record.lastKnown == Self.place)
    }

    @Test func aReportEndsALostMark() {
        run(1)
        #expect(record.phase == .lost)
        watch(distance: 100, isTargetHigh: true)
        run(1.1)
        #expect(record.phase == .noticed)
        #expect(record.lostSeconds == 0)
    }
}
