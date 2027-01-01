// The casting hands' cues as pure rules: which MGEF sound kind starts and stops at each
// step of a cast, when the casting art shows, and how a release waits for its event
// (docs/skyrim/magic/spellcasting.md#casting-cues).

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

    /// It charges until the spell-fire event, in its ready phase too, and has no Ready sound.
    @Test func aConcentrationSpellChargesAndThenLoopsItsCastLoop() {
        let charging = Self.hand(.charging, concentration: true)
        let waiting = Self.hand(.ready, concentration: true)
        let running = Self.hand(.concentrating, concentration: true)
        #expect(CastingCueRule.cues(from: Self.hand(.idle), to: charging, cast: nil)
            == [CastingCue(.sound(.charge), starts: true, spell: Self.flames)])
        #expect(CastingCueRule.cues(from: charging, to: waiting, cast: nil).isEmpty)
        let stops = CastingCue(.sound(.charge), starts: false, spell: Self.flames)
        let loops = CastingCue(.sound(.castLoop), starts: true, spell: Self.flames)
        #expect(CastingCueRule.cues(from: waiting, to: running, cast: Self.flames)
            == [stops, CastingCue(.sound(.release), starts: true, spell: Self.flames), loops])
        #expect(CastingCueRule.cues(
            from: waiting, to: running, cast: Self.flames, isPlayer: false
        ) == [stops, loops], "only the player gets the Release sound")
        #expect(CastingCueRule.cues(from: running, to: running, cast: nil).isEmpty)
    }

    @Test func aSpellWithoutAChargeTimeStillSoundsItsCharge() {
        let ready = CastingHandView(phase: .ready, spell: Self.flames, chargesAtOnce: true)
        let cues = CastingCueRule.cues(from: Self.hand(.idle), to: ready, cast: nil)
        #expect(cues == [
            CastingCue(.sound(.charge), starts: true, spell: Self.flames),
            CastingCue(.sound(.ready), starts: true, spell: Self.flames)
        ])
    }

    @Test func theDrawSoundLastsWhileADrawnHandHoldsTheSpell() {
        #expect(CastingCueRule.drawCues(from: [], to: [Self.flames])
            == [CastingCue(.sound(.drawSheathe), starts: true, spell: Self.flames)])
        #expect(CastingCueRule.drawCues(from: [Self.flames], to: [Self.flames]).isEmpty)
        #expect(CastingCueRule.drawCues(from: [Self.flames], to: [Self.heal]) == [
            CastingCue(.sound(.drawSheathe), starts: false, spell: Self.flames),
            CastingCue(.sound(.drawSheathe), starts: true, spell: Self.heal)
        ])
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
