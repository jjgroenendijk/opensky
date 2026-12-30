// `HasLOS`, `IsDetectedBy`, `GetCurrentPackage`, `GetLightLevel`, and
// `Utility.WaitMenuMode` over synthetic perception, light, and package answers.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeActorAwarenessTests {
    private static let otherID: UInt32 = PapyrusNativeReferenceFixture.doorID

    private func call(
        _ fixture: PapyrusNativeReferenceFixture,
        _ name: String,
        arguments: [PapyrusValue] = []
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", name, receiver: fixture.receiver, arguments: arguments
        ))
    }

    private struct Sight {
        let observer: ReferenceKey
        let target: ReferenceKey
        let sees: Bool
        let detected: Bool

        init(_ observer: ReferenceKey, _ target: ReferenceKey, _ sees: Bool, _ detected: Bool) {
            self.observer = observer
            self.target = target
            self.sees = sees
            self.detected = detected
        }
    }

    private func pairs(
        _ fixture: PapyrusNativeReferenceFixture,
        _ entries: [Sight]
    ) {
        var map: [DetectionPairKey: DetectionPairState] = [:]
        for entry in entries {
            var state = DetectionPairState(value: entry.detected ? 1 : 0)
            state.hasLineOfSight = entry.sees
            map[DetectionPairKey(observer: entry.observer, target: entry.target)] = state
        }
        fixture.session.bridge.natives.perception.detection = { DetectionResolution(pairs: map) }
    }

    @Test func hasLOSAsksThisActorAboutTheOther() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let other = PapyrusNativeReferenceFixture.key(Self.otherID)
        pairs(fixture, [
            Sight(fixture.key, other, true, false),
            Sight(other, fixture.key, false, true)
        ])
        let argument = PapyrusValue.object(fixture.handle(Self.otherID))
        #expect(call(fixture, "IsDetectedBy", arguments: [argument]) == .returned(.boolean(true)))
    }

    @Test func anUntrackedPairOrNoPerceptionFails() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let argument = PapyrusValue.object(fixture.handle(Self.otherID))
        pairs(fixture, [])
        #expect(PapyrusWorldFixture.isInvalidArguments(
            call(fixture, "IsDetectedBy", arguments: [argument])
        ))
    }

    @Test func lineOfSightIsWhatTheSessionSees() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let player = PapyrusValue.object(fixture.session.world.objectHandle(for: .player))
        #expect(PapyrusWorldFixture.isInvalidArguments(
            call(fixture, "HasLOS", arguments: [player])
        ))
        var answer = LineOfSightWatch.Answer.checked(true)
        fixture.session.bridge.natives.perception.lookAtTarget = { _, _ in answer }
        #expect(call(fixture, "HasLOS", arguments: [player]) == .returned(.boolean(true)))
        answer = .unavailable
        #expect(call(fixture, "HasLOS", arguments: [player]) == .returned(.boolean(false)))
        // The fixture's own object is no actor.
        for argument in [PapyrusValue.none, .object(fixture.receiver)] {
            #expect(PapyrusWorldFixture.isInvalidArguments(
                call(fixture, "HasLOS", arguments: [argument])
            ))
        }
    }

    @Test func getCurrentPackageNamesThePackageOrNone() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let package = FormID(0x0000_0123)
        fixture.session.bridge.natives.session
            .currentPackage = { $0 == fixture.key ? package : nil }
        let expected = fixture.session.world.objectHandle(
            for: .plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x123)
        )
        #expect(call(fixture, "GetCurrentPackage") == .returned(.object(expected)))
        fixture.session.bridge.natives.session.currentPackage = { _ in nil }
        #expect(call(fixture, "GetCurrentPackage") == .returned(.none))
    }

    @Test func waitMenuModeSuspendsCountingMenuTime() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let result = fixture.registry.invoke(PapyrusNativeCall(
            kind: .staticFunction, scriptName: "Utility", functionName: "WaitMenuMode",
            receiver: nil, arguments: [.float(2)], returnType: .none
        ))
        #expect(result == .suspended(.realSecondsWithMenus(2)))
    }

    @Test func lightLevelIsWhatTheSessionReadsOfTheActor() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        guard case .failed = call(fixture, "GetLightLevel") else {
            Issue.record("GetLightLevel answered without a session")
            return
        }
        var asked: ReferenceKey?
        fixture.session.bridge.natives.perception.lightLevel = { actor in
            asked = actor
            return 25
        }
        #expect(call(fixture, "GetLightLevel") == .returned(.float(25)))
        #expect(asked == fixture.key)
    }
}
