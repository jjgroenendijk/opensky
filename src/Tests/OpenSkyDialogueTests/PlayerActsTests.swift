// The list of the player's recent acts. docs/skyrim/dialogue/player-comments.md#the-acts.

@testable import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import Testing

struct PlayerActsTests {
    private static let cup = ReferenceKey.plugin(name: "base.esm", objectID: 1)
    private static let bowl = ReferenceKey.plugin(name: "base.esm", objectID: 2)

    @Test func eachActHasItsNumberAndItsLine() {
        let lines: [(Int, FourCC)] = [
            (1, "SWMW"), (2, "PCPS"), (3, "FIWE"), (4, "ZKEY"), (6, "KNOO"), (7, "STOF"),
            (8, "PIRN"), (9, "DEOB"), (10, "LOOB"), (11, "PICT"), (12, "PCSS"), (13, "PCSH")
        ]
        #expect(PlayerAct.allCases.count == lines.count)
        for (number, subtype) in lines {
            #expect(PlayerAct(rawValue: number)?.line.subtype == subtype)
        }
        #expect(PlayerAct.allCases.filter(\.needsOwner) == [.grab, .pushObject])
        #expect(PlayerAct.allCases.filter(\.needsCrosshair)
            == [.grab, .destroy, .lookAtLocked, .lookAtActorSneaking])
    }

    @Test func anActLastsASecondAndTheNewestCounts() {
        var acts = PlayerActs()
        let took1 = acts.record(.shout, on: nil, now: 0)
        #expect(took1)
        let took2 = acts.record(.pushObject, on: Self.cup, now: 0.5)
        #expect(took2)
        let newest1 = acts.newest(now: 0.9)
        #expect(newest1?.act == .pushObject)
        let newest2 = acts.newest(now: 1.4)
        #expect(newest2?.object == Self.cup)
        let newest3 = acts.newest(now: 1.5)
        #expect(newest3 == nil)
    }

    @Test func theSameActOnTheSameObjectOnlyLastsLonger() {
        var acts = PlayerActs()
        let took3 = acts.record(.pushObject, on: Self.cup, now: 0)
        #expect(took3)
        let took4 = acts.record(.pushObject, on: Self.cup, now: 0.5)
        #expect(!took4)
        let took5 = acts.record(.pushObject, on: Self.bowl, now: 0.5)
        #expect(took5)
        let took6 = acts.record(.pushObject, on: Self.cup, now: 1.5)
        #expect(took6)
    }

    @Test func aGrabStaysUntilItIsRemoved() {
        var acts = PlayerActs()
        let took7 = acts.record(.grab, on: Self.cup, now: 0)
        #expect(took7)
        let took8 = acts.record(.shot, on: nil, now: 10)
        #expect(took8)
        let newest4 = acts.newest(now: 10.5)
        #expect(newest4?.act == .shot)
        let newest5 = acts.newest(now: 50)
        #expect(newest5?.act == .grab)
        acts.remove(.grab)
        let newest6 = acts.newest(now: 50)
        #expect(newest6 == nil)
    }
}
