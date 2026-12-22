// An action whose actor talks to the player is skipped, and one whose actor dies is done.

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyWorldState
import Testing

@MainActor
struct SceneActionSkipTests {
    private let speaker = DialogueRuntimeFixture.speakerKey

    private static let timer: (UInt16, [(String, Data)]) = (2, [("SNAM", ESMFixture.f32(1))])
    private static let line: (UInt16, [(String, Data)]) = (
        0, [("DATA", ESMFixture.u32(DialogueRuntimeFixture.ordinaryTopic))]
    )
    private static let package: (UInt16, [(String, Data)]) = (
        1, [("PNAM", ESMFixture.u32(SceneFixture.walkPackage))]
    )

    /// One phase: `action` on alias 0, whose actor has no behaviour flags, and a timer of
    /// 3 seconds without an actor that holds the phase.
    private func playing(
        _ action: (type: UInt16, payload: [(String, Data)]),
        prepare: (SceneDriver) -> Void = { _ in }
    ) throws -> SceneDriver {
        func start(_ type: UInt16, index: UInt32) -> [(String, Data)] {
            [
                ("ANAM", ESMFixture.u16(type)), ("INAM", ESMFixture.u32(index)),
                ("SNAM", ESMFixture.u32(0)), ("ENAM", ESMFixture.u32(0))
            ]
        }
        var first = start(action.type, index: 1)
        first.insert(("ALID", ESMFixture.i32(0)), at: 1)
        let head: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("SkipScene")), ("HNAM", Data()), ("NEXT", Data()),
            ("NEXT", Data()), ("HNAM", Data()), ("ALID", ESMFixture.i32(0)),
            ("DNAM", ESMFixture.u32(0))
        ]
        let hold: [(String, Data)] = start(2, index: 2)
            + [("SNAM", ESMFixture.f32(3)), ("ANAM", Data())]
        var fields = head
        fields += first
        fields += action.payload
        fields.append(("ANAM", Data()))
        fields += hold
        fields.append(("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest)))
        let driver = try SceneDriver(CatalogScene(
            formID: FormID(0x4006),
            key: .plugin(name: DialogueFixture.pluginName, objectID: 0x4006),
            scene: Scene(record: ESMFixture.record("SCEN", formID: 0x4006, fields: fields))
        ))
        prepare(driver)
        try driver.start()
        _ = try driver.run(until: .actionStarted(1))
        return driver
    }

    @Test func aSkippedActionStartsInTheFirstFrameItsActorIsFree() throws {
        let driver = try playing(Self.timer) { $0.host.statuses[speaker] = .inPlayerDialogue }
        #expect(driver.state()?.isRunning(0) == false)
        #expect(try driver.frames(4).allSatisfy(\.isEmpty))
        driver.host.statuses[speaker] = nil
        #expect(try driver.frames(1) == [[.actionStarted(0)]])
    }

    /// The timer of 1 second is 16 frames. It stands still for the 16 frames of the talk.
    @Test func theClockOfASkippedActionStandsStill() throws {
        let driver = try playing(Self.timer)
        try driver.frames(8)
        driver.host.statuses[speaker] = .inPlayerDialogue
        #expect(try driver.frames(16).allSatisfy(\.isEmpty))
        driver.host.statuses[speaker] = nil
        #expect(try driver.frames(7).allSatisfy(\.isEmpty))
        #expect(try driver.frames(1) == [[.actionCompleted(0)]])
    }

    /// A line goes on during the talk, and the scene sees its end in the next update.
    @Test func aLineGoesOnWhileItsActionIsSkipped() throws {
        let driver = try playing(Self.line) { $0.host.lineSeconds = 1 }
        driver.host.statuses[speaker] = .inPlayerDialogue
        #expect(try driver.frames(20).allSatisfy(\.isEmpty))
        driver.host.statuses[speaker] = nil
        #expect(try driver.frames(1) == [[.actionCompleted(0)]])
    }

    @Test func aDeathEndsAPackageAndASaidLine() throws {
        for action in [Self.package, Self.line] {
            let driver = try playing(action)
            #expect(try driver.frames(2).allSatisfy(\.isEmpty))
            driver.host.statuses[speaker] = .dead
            #expect(try driver.frames(1) == [[.actionCompleted(0)]])
        }
    }

    /// A line whose voice still loads, and a timer, do not see the death.
    @Test func aDeathLeavesAnUnsaidLineAndATimer() throws {
        let unsaid = try playing(Self.line) { $0.host.lineSeconds = nil }
        unsaid.host.statuses[speaker] = .dead
        #expect(try unsaid.frames(3).allSatisfy(\.isEmpty))
        let timer = try playing(Self.timer)
        timer.host.statuses[speaker] = .dead
        #expect(try timer.frames(3).allSatisfy(\.isEmpty))
    }
}
