// The casting hands' cues as pure rules: which MGEF sound kind starts and stops at each
// step of a cast, when the casting art shows, and how a release waits for its event.
// Semantics: CK wiki "Magic Effect", Sounds and Visual Effects.

@testable import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

struct CastingCueTests {
    private static let flames = ReferenceKey.plugin(name: "base.esm", objectID: 0x700)

    private static func hand(_ phase: SpellCastPhase, concentration: Bool = false)
        -> CastingHandView
    {
        CastingHandView(
            phase: phase, spell: phase == .idle ? nil : flames, isConcentration: concentration
        )
    }

    @Test func aPressStartsTheChargeSound() {
        let cues = CastingCueRule.cues(from: Self.hand(.idle), to: Self.hand(.charging), cast: nil)
        #expect(cues == [CastingCue(.sound(.charge), starts: true, spell: Self.flames)])
    }

    private static let heal = ReferenceKey.plugin(name: "base.esm", objectID: 0x701)

    @Test func aHandsArtFollowsTheSpellItShouldShow() {
        #expect(CastingCueRule.artCues(.left, shown: nil, wanted: Self.flames) == [
            CastingCue(.art(.left), starts: true, spell: Self.flames)
        ])
        #expect(CastingCueRule.artCues(.left, shown: Self.flames, wanted: Self.flames).isEmpty)
        #expect(CastingCueRule.artCues(.right, shown: Self.flames, wanted: Self.heal) == [
            CastingCue(.art(.right), starts: false, spell: Self.flames),
            CastingCue(.art(.right), starts: true, spell: Self.heal)
        ])
        #expect(CastingCueRule.artCues(.right, shown: Self.heal, wanted: nil) == [
            CastingCue(.art(.right), starts: false, spell: Self.heal)
        ])
    }

    @Test func reachingReadySwapsTheChargeSoundForTheReadySound() {
        let cues = CastingCueRule.cues(from: Self.hand(.charging), to: Self.hand(.ready), cast: nil)
        #expect(cues == [
            CastingCue(.sound(.charge), starts: false, spell: Self.flames),
            CastingCue(.sound(.ready), starts: true, spell: Self.flames)
        ])
    }

    /// Release "plays when the player releases the button and successfully casts".
    @Test func onlyACastReleaseSoundsTheRelease() {
        let cast = CastingCueRule.cues(
            from: Self.hand(.ready), to: Self.hand(.idle), cast: Self.flames
        )
        #expect(cast.contains(CastingCue(.sound(.release), starts: true, spell: Self.flames)))

        let cancelled = CastingCueRule.cues(
            from: Self.hand(.ready), to: Self.hand(.idle), cast: nil
        )
        #expect(!cancelled.contains { $0.what == .sound(.release) })
    }

    /// Charge is for fire-and-forget spells; a concentration spell loops its Cast Loop.
    @Test func aConcentrationSpellLoopsItsCastLoopOnly() {
        let charging = CastingCueRule.cues(
            from: Self.hand(.idle), to: Self.hand(.charging, concentration: true), cast: nil
        )
        #expect(!charging.contains { $0.what == .sound(.charge) })
        let held = CastingCueRule.cues(
            from: Self.hand(.charging, concentration: true),
            to: Self.hand(.concentrating, concentration: true),
            cast: nil
        )
        #expect(held == [CastingCue(.sound(.castLoop), starts: true, spell: Self.flames)])
    }

    @Test func drawingOrSheathingSoundsEachReadiedSpellOnce() {
        let cues = CastingCueRule.drawCues(
            drawn: false, now: true, readied: [Self.flames, Self.flames]
        )
        #expect(cues == [CastingCue(.sound(.drawSheathe), starts: true, spell: Self.flames)])
        #expect(CastingCueRule.drawCues(drawn: nil, now: true, readied: [Self.flames]).isEmpty)
        #expect(CastingCueRule.drawCues(drawn: true, now: true, readied: [Self.flames]).isEmpty)
    }

    @Test func aReleaseWaitsForItsHandsSpellFireEvent() {
        var latch = SpellReleaseLatch()
        let released = latch.hold(.right, state: (false, .ready), fired: false, hasGraph: true)
        #expect(released && latch.isWaiting(.right))
        let waiting = latch.hold(.right, state: (false, .ready), fired: false, hasGraph: true)
        #expect(waiting)
        let fired = latch.hold(.right, state: (false, .ready), fired: true, hasGraph: true)
        #expect(!fired && !latch.isWaiting(.right))
    }

    /// No time limit while a graph runs; without one nothing throws the spell.
    @Test func onlyAReleaseWithoutAGraphFiresOnItsOwn() {
        var latch = SpellReleaseLatch()
        let waits = (0 ..< 1000).map { _ in
            latch.hold(.left, state: (false, .ready), fired: false, hasGraph: true)
        }
        #expect(!waits.contains(false))
        let held = latch.hold(.left, state: (false, .ready), fired: false, hasGraph: false)
        #expect(!held && !latch.isWaiting(.left))
    }

    @Test func aChargingHandIsNotHeldBack() {
        var latch = SpellReleaseLatch()
        let held = latch.hold(.right, state: (false, .charging), fired: false, hasGraph: true)
        #expect(!held && !latch.isWaiting(.right))
    }
}
