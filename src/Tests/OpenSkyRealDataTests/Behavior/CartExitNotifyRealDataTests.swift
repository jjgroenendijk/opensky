// The cart exit idles reach a state of `0_master.hkx` that sends `ExitCartEnd` as it
// ends, and plays its clip once. The seat idles loop, so a rider stays seated.
// Names only.

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyGameData
import Testing

struct CartExitNotifyRealDataTests {
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theCartExitStatesSendExitCartEnd() throws {
        let index = try Self.masterIndex()
        // The carriage quest fills its player and passenger exits with the prisoner
        // idles, then waits for `ExitCartEnd`; it never calls `SetVehicle(None)` on them.
        let events = [
            "IdleCartDriverExit", "IdleCartPrisonerAExit", "IdleCartPrisonerBExit",
            "IdleCartPrisonerCExit", "IdleCartPrisonerDExit"
        ]
        for event in events {
            let clip = try #require(
                index.clip(forEvent: event, behaviorFile: "0_master.hkx"),
                "\(event)"
            )
            #expect(clip.notify.enter.contains("ExitCartBegin"), "\(event)")
            #expect(clip.notify.exit == ["ExitCartEnd"], "\(event)")
            #expect(!clip.loops, "\(event)")
        }
    }

    /// The quick exit ends the ride as its state starts
    /// (docs/skyrim/world/vehicles.md#the-quick-exit).
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theQuickExitSendsBothEventsOnEntry() throws {
        let clip = try #require(
            Self.masterIndex().clip(
                forEvent: "IdleCartExitInstant", behaviorFile: "0_master.hkx"
            )
        )
        #expect(clip.stateName == "SpecialCartExitIdle")
        #expect(clip.notify.enter == ["ExitCartBegin", "ExitCartEnd"])
        #expect(clip.notify.exit.isEmpty)
    }

    /// Each exit clip's trigger near its end is the event that takes the graph out of the
    /// cart state, read from the graph's transitions (docs/skyrim/world/vehicles.md).
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func eachExitClipLeavesOnItsTrigger() throws {
        let index = try Self.masterIndex()
        let expected = [
            "IdleCartPrisonerAExit": "OffsetBoundStandingStart",
            "IdleCartPrisonerBExit": "OffsetBoundStandingCartStart",
            "IdleCartPrisonerCExit": "OffsetBoundStandingCartStart",
            "IdleCartPrisonerDExit": "OffsetBoundStandingCartStart",
            "IdleCartDriverExit": "CartExit"
        ]
        for (event, trigger) in expected {
            let clip = try #require(
                index.clip(forEvent: event, behaviorFile: "0_master.hkx"),
                "\(event)"
            )
            #expect(
                clip.leavingTriggers.map(\.name) == [trigger],
                """
                \(event): triggers \(clip.triggers.map(\.name)), \
                leaving \(clip.leavingEvents.sorted())
                """
            )
        }
    }

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theCartSeatStatesLoop() throws {
        let index = try Self.masterIndex()
        for event in ["IdleCartPrisonerAIdle", "IdleCartPrisonerCIdle", "IdleCartDriverIdle"] {
            let clip = try #require(
                index.clip(forEvent: event, behaviorFile: "0_master.hkx"),
                "\(event)"
            )
            #expect(clip.loops, "\(event)")
        }
    }

    private static func masterIndex() throws -> BehaviorEventClipIndex {
        let root = try #require(RealDataEnvironment.dataRoot)
        let vfs = VirtualFileSystem(root: root)
        // A reference names its file from the project folder, such as
        // `Behaviors\MT_Behavior.hkx`; the test names the root file alone.
        let project = "meshes\\actors\\character\\"
        return BehaviorEventClipIndex { name in
            let folder = name.contains("\\") || name.contains("/") ? "" : "behaviors\\"
            guard
                let path = IdlePlaybackResolver.behaviorPath(folder + name, project: project),
                let data = try? vfs.contents(forPath: path),
                let file = try? HKXFile(data: data)
            else { return nil }
            return try? HKXObjectGraph(file: file)
        }
    }
}
