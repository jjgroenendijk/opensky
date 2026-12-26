// Which animation objects an actor holds after its graph's events. Editor IDs are invented.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldInterface
import Testing

@MainActor
struct AnimationObjectLedgerTests {
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x600)

    private func ledger() throws -> AnimationObjectLedger {
        let records = ["TestAxe", "TestList"].enumerated().map { index, name in
            ESMFixture.recordBytes("ANIO", formID: UInt32(0x10 + index), fields: [
                ("EDID", ESMFixture.zstring(name)),
                ("BNAM", ESMFixture.zstring(name + "Unequip"))
            ])
        }
        let store = try IdleStore(plugins: [("Test.esm", ESMFixture.plugin(records: records))])
        return AnimationObjectLedger(
            records: store.animatedObjects,
            worker: ImmediateAssetLoadWorker { key in
                .attached(editorID: key.editorID, modelPath: key.editorID + ".nif", bone: "Hand")
            }
        )
    }

    private func hear(
        _ events: [String], _ ledger: AnimationObjectLedger, endsWithIdle: Bool = false
    ) -> Bool {
        let changed = ledger.hear(
            events, on: Self.actor, project: "test\\", endsWithIdle: endsWithIdle
        )
        _ = ledger.props(of: Self.actor)
        _ = ledger.drain()
        return changed
    }

    private func shown(_ ledger: AnimationObjectLedger) -> [String] {
        ledger.props(of: Self.actor).filter(\.isShown).map(\.modelPath)
    }

    @Test func aLoadedObjectIsHiddenUntilItsDraw() throws {
        let ledger = try ledger()
        #expect(hear(["AnimObjLoad.TestAxe"], ledger))
        #expect(ledger.props(of: Self.actor).map(\.isShown) == [false])
        #expect(hear(["AnimObjDraw.testaxe"], ledger))
        #expect(shown(ledger) == ["testaxe.nif"])
        #expect(!hear(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], ledger), "no second one")
    }

    @Test func aDrawWithoutALoadOrARecordShowsNothing() throws {
        let ledger = try ledger()
        #expect(!hear(["AnimObjDraw.TestAxe", "AnimObjLoad.TestGore"], ledger))
        #expect(ledger.props(of: Self.actor).isEmpty)
    }

    @Test func objectsStackAndEachLeavesOnItsOwnEvent() throws {
        let ledger = try ledger()
        #expect(hear([
            "AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe",
            "AnimObjLoad.TestList", "AnimObjDraw.TestList"
        ], ledger))
        #expect(shown(ledger) == ["testaxe.nif", "testlist.nif"])
        #expect(hear(["testaxeunequip"], ledger))
        #expect(shown(ledger) == ["testlist.nif"])
    }

    @Test func onlyAnObjectOfAnIdleWithoutAGraphEndsWithIt() throws {
        let ledger = try ledger()
        _ = hear(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], ledger, endsWithIdle: true)
        _ = hear(["AnimObjLoad.TestList", "AnimObjDraw.TestList"], ledger)
        #expect(ledger.endIdle(of: Self.actor))
        #expect(shown(ledger) == ["testlist.nif"])
        #expect(!ledger.endIdle(of: Self.actor))
        ledger.release(Self.actor)
        #expect(ledger.held.isEmpty)
    }

    @Test func anObjectTheGraphLoadsAgainOutlivesTheIdle() throws {
        let ledger = try ledger()
        _ = hear(["AnimObjLoad.TestAxe", "AnimObjDraw.TestAxe"], ledger, endsWithIdle: true)
        _ = hear(["AnimObjLoad.TestAxe"], ledger)
        #expect(!ledger.endIdle(of: Self.actor))
        #expect(shown(ledger) == ["testaxe.nif"])
    }
}
