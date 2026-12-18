// The map and the skills menu open the session's fade overlay. Without a session, a fade
// to black runs its action at once and the other fades do nothing.

import Foundation
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkySessionTesting
import Testing

@MainActor
struct MenuFadeOverlayAdapterTests {
    private let host = MenuHost()

    @Test func theMapFadesTheSessionOverlay() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let map = MapWorldAdapter(game: host)
        map.fadeOverlayToBlack(length: 0.5, then: nil)
        map.fadeOverlayFromBlack(hold: 0.25, length: 1)
        map.cutFadeOverlayToBlack()
        #expect(session.fadeToBlackCalls.map(\.hold) == [0])
        #expect(session.fadeToBlackCalls.map(\.length) == [0.5])
        #expect(session.fadeFromBlackCalls.map(\.hold) == [0.25])
        #expect(session.fadeFromBlackCalls.map(\.length) == [1])
        #expect(session.cutToBlackCallCount == 1)
    }

    @Test func theSkillsMenuFadesTheSessionOverlay() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let skills = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
            .skillsRace
        skills.fadeOverlayToBlack(length: 2, then: nil)
        skills.fadeOverlayFromBlack(hold: 0, length: 3)
        skills.cutFadeOverlayToBlack()
        #expect(session.fadeToBlackCalls.map(\.length) == [2])
        #expect(session.fadeFromBlackCalls.map(\.length) == [3])
        #expect(session.cutToBlackCallCount == 1)
    }

    @Test func withoutASessionAFadeToBlackActsAtOnce() {
        host.gameSession = nil
        var ran = 0
        let map = MapWorldAdapter(game: host)
        map.fadeOverlayToBlack(length: 1) { ran += 1 }
        map.fadeOverlayFromBlack(hold: 0, length: 1)
        map.cutFadeOverlayToBlack()
        let skills = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
            .skillsRace
        skills.fadeOverlayToBlack(length: 1) { ran += 1 }
        skills.fadeOverlayFromBlack(hold: 0, length: 1)
        skills.cutFadeOverlayToBlack()
        #expect(ran == 2)
    }

    @Test func theDefaultOverlayActsAtOnce() {
        final class NoOverlay: MenuFadeOverlay {}
        let overlay = NoOverlay()
        var ran = false
        overlay.fadeOverlayToBlack(length: 1) { ran = true }
        overlay.fadeOverlayFromBlack(hold: 0, length: 1)
        overlay.cutFadeOverlayToBlack()
        #expect(ran)
    }
}
