// Line-of-sight registrations: the first check reports the state a full registration
// starts in, single registrations end after their event, one real check ends a frame, and
// only the registering instance hears an event.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusLineOfSightTests {
    private typealias Fixture = PapyrusNativeReferenceFixture
    private static let instance = PapyrusInstanceKey(reference: .player, scriptName: "Quest")
    private static let pair = LineOfSightWatch.Pair(
        viewer: .player, target: Fixture.key(Fixture.doorID)
    )

    private static func step(
        _ watch: inout LineOfSightWatch, _ answer: LineOfSightWatch.Answer
    ) -> [Bool] {
        watch.step(isLive: { _ in true }, look: { _ in answer }).map(\.gained)
    }

    private static func pair(_ number: UInt64) -> LineOfSightWatch.Pair {
        LineOfSightWatch.Pair(viewer: .player, target: .generated(number))
    }

    @Test func aFullRegistrationReportsItsStartAndEveryChange() {
        var watch = LineOfSightWatch()
        watch.register(Self.instance, Self.pair, mode: .both)
        #expect(Self.step(&watch, .refused) == [false])
        #expect(Self.step(&watch, .checked(false)).isEmpty)
        #expect(Self.step(&watch, .unavailable).isEmpty)
        #expect(Self.step(&watch, .checked(true)) == [true])
        #expect(Self.step(&watch, .refused) == [false])
    }

    @Test func aSingleRegistrationEndsAtTheFirstCheckThatFindsItsState() {
        var watch = LineOfSightWatch()
        watch.register(Self.instance, Self.pair, mode: .singleGain)
        #expect(Self.step(&watch, .checked(false)).isEmpty)
        #expect(Self.step(&watch, .checked(true)) == [true])
        #expect(watch.isEmpty)
        watch.register(Self.instance, Self.pair, mode: .singleLost)
        #expect(Self.step(&watch, .checked(true)).isEmpty)
        #expect(Self.step(&watch, .checked(false)) == [false])
        #expect(watch.isEmpty)
    }

    /// The state stays, so a full registration that comes again sends nothing, and a single
    /// one whose state is already true sends its event.
    @Test func aSecondRegistrationReplacesOnlyTheKind() {
        var watch = LineOfSightWatch()
        watch.register(Self.instance, Self.pair, mode: .both)
        #expect(Self.step(&watch, .checked(true)) == [true])
        watch.register(Self.instance, Self.pair, mode: .both)
        #expect(watch.entriesInTurn.count == 1)
        #expect(Self.step(&watch, .checked(true)).isEmpty)
        watch.register(Self.instance, Self.pair, mode: .singleGain)
        #expect(Self.step(&watch, .checked(true)) == [true])
        #expect(watch.isEmpty)
    }

    @Test func aFrameEndsAfterOneRealCheckAndTheNextGoesOn() {
        var watch = LineOfSightWatch()
        for number in 1 ... 4 {
            watch.register(Self.instance, Self.pair(UInt64(number)), mode: .both)
        }
        var looks: [ReferenceKey] = []
        let look: (LineOfSightWatch.Pair) -> LineOfSightWatch.Answer = { pair in
            looks.append(pair.target)
            return pair.target == .generated(1) ? .refused : .checked(true)
        }
        #expect(watch.step(isLive: { _ in true }, look: look).map(\.gained) == [false, true])
        #expect(looks == [.generated(1), .generated(2)])
        looks = []
        _ = watch.step(isLive: { _ in true }, look: look)
        #expect(looks == [.generated(3)])
        watch.unregister(Self.instance, Self.pair(1))
        #expect(watch.entriesInTurn.map(\.pair.target)
            == [.generated(4), .generated(2), .generated(3)])
    }

    @Test func aFrameOfCheapRefusalsGoesRoundOnce() {
        var watch = LineOfSightWatch()
        for number in 1 ... 3 {
            watch.register(Self.instance, Self.pair(UInt64(number)), mode: .singleLost)
        }
        #expect(Self.step(&watch, .refused) == [false, false, false])
        #expect(watch.isEmpty)
        #expect(Self.step(&watch, .refused).isEmpty)
    }

    @Test func aRetiredInstanceLosesItsRegistrations() {
        var watch = LineOfSightWatch()
        watch.register(Self.instance, Self.pair, mode: .both)
        #expect(watch.step(isLive: { _ in false }, look: { _ in .checked(true) }).isEmpty)
        #expect(watch.isEmpty)
    }

    @Test func aBallInTheViewOnlyHasToTouchIt() {
        let view = LineOfSightWatch.View(
            forward: SIMD3(0, 1, 0), right: SIMD3(1, 0, 0), up: SIMD3(0, 0, 1),
            tanHalfWidth: 1, tanHalfHeight: 0.5
        )
        #expect(view.touches(ballAt: SIMD3(0.9, 1, 0.4), radius: 0))
        #expect(!view.touches(ballAt: SIMD3(12, 10, 0), radius: 1))
        // 2 units past the edge of a 45 degree side is 1.41 units from its plane.
        #expect(view.touches(ballAt: SIMD3(12, 10, 0), radius: 1.5))
        #expect(!view.touches(ballAt: SIMD3(0, 10, 6), radius: 0.5))
        #expect(!view.touches(ballAt: SIMD3(0, -2, 0), radius: 1))
    }

    @Test func theNativesRegisterAndTheBridgeQueuesTheEvents() throws {
        let fixture = try Fixture.make(events: [
            ("OnGainLOS", PapyrusWorldFixture.probeBody(note: "gain")),
            ("OnLostLOS", PapyrusWorldFixture.probeBody(note: "lost"))
        ])
        let world = fixture.session.world
        let handle = try #require(world.instancesByKey[
            PapyrusInstanceKey(reference: fixture.key, scriptName: "Lever")
        ])
        let register = { (name: String) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Form", name, receiver: handle,
                arguments: [.object(world.objectHandle(for: .player)), .object(fixture.receiver)]
            ))
        }
        #expect(register("RegisterForSingleLOSGain") == .returned(.none))
        var answer = LineOfSightWatch.Answer.checked(false)
        fixture.session.bridge.natives.perception.lookAtTarget = { _, _ in answer }
        #expect(fixture.session.bridge.lineOfSight.queueLineOfSightEvents() == 0)
        answer = .checked(true)
        #expect(fixture.session.bridge.lineOfSight.queueLineOfSightEvents() == 1)
        #expect(fixture.session.bridge.lineOfSight.queueLineOfSightEvents() == 0)
        PapyrusWorldFixture.drain(world)
        #expect(fixture.session.dispatch.notes == ["gain"])
        #expect(register("RegisterForLOS") == .returned(.none))
        #expect(register("UnregisterForLOS") == .returned(.none))
        #expect(fixture.session.bridge.lineOfSight.queueLineOfSightEvents() == 0)
    }

    /// No call can watch an NPC and an object that is no actor.
    @Test func aRegistrationNamesWhyItIsRefused() throws {
        let fixture = try Fixture.make()
        let world = fixture.session.world
        let door = PapyrusValue.object(fixture.handle(Fixture.doorID))
        let refusals: [([PapyrusValue], String)] = [
            ([.none, .none], "Cannot register for LOS from a None actor"),
            ([door, .none], "Cannot register for LOS for a None target"),
            ([door, door], "Cannot register for LOS between a non-player actor and a non-actor")
        ]
        for name in ["RegisterForLOS", "RegisterForSingleLOSGain", "RegisterForSingleLOSLost"] {
            for (arguments, text) in refusals {
                let result = fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                    "Form", name, receiver: fixture.receiver, arguments: arguments
                ))
                guard case let .failed(.invalidArguments(_, detail)) = result else {
                    Issue.record("\(name) took \(arguments)")
                    continue
                }
                #expect(detail == text)
            }
        }
        #expect(world.lineOfSight.isEmpty)
    }
}
