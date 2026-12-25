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
        acts.record(.shout, on: nil, now: 0)
        acts.record(.pushObject, on: Self.cup, now: 0.5)
        #expect(acts.contains(.shout, now: 0.9))
        #expect(!acts.contains(.shout, now: 1))
        let present = acts.newest(now: 1.4)
        #expect(present?.act == .pushObject)
        #expect(present?.object == Self.cup)
        let past = acts.newest(now: 1.5)
        #expect(past == nil)
    }

    /// The act is in the list once, with its last object and a new second.
    @Test func aRepeatGoesToTheFrontWithItsNewObject() {
        var acts = PlayerActs()
        acts.record(.pushObject, on: Self.cup, now: 0)
        acts.record(.swing, on: nil, now: 0.5)
        acts.record(.pushObject, on: Self.bowl, now: 0.75)
        let repeated = acts.newest(now: 1.25)
        #expect(repeated?.act == .pushObject)
        #expect(repeated?.object == Self.bowl)
        acts.remove(.pushObject)
        let older = acts.newest(now: 1.25)
        #expect(older?.act == .swing)
    }

    @Test func aGrabStaysUntilItIsRemoved() {
        var acts = PlayerActs()
        acts.record(.grab, on: Self.cup, now: 0)
        acts.record(.shot, on: nil, now: 10)
        let shot = acts.newest(now: 10.5)
        #expect(shot?.act == .shot)
        let grab = acts.newest(now: 50)
        #expect(grab?.act == .grab)
        acts.remove(.grab)
        let end = acts.newest(now: 50)
        #expect(end == nil)
    }
}
