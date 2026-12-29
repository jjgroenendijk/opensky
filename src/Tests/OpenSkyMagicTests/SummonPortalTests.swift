// The portal, the arrival clip, and the bond of a summon
// (docs/skyrim/magic/archetypes.md#the-start-of-a-summon).

import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

struct SummonPortalTests {
    private static let arrival = SummonArrival(
        base: FormID(1), spot: SIMD3(1, 2, 3), caster: .player
    )

    private static func portal() -> SummonPortal {
        SummonPortal(
            artID: 7, holder: .player, sequence: 1, spot: arrival.spot, arrival: arrival
        )
    }

    @Test func theCreatureComesWithTheEventOfTheArt() {
        var portal = Self.portal()
        #expect(portal.advance(by: 1, events: SummonPortalEvents()) == SummonPortal.Step())
        let placed = portal.advance(by: 0.1, events: SummonPortalEvents(placesActor: true))
        #expect(placed == SummonPortal.Step(arrival: Self.arrival))
        let later = portal.advance(by: 0.1, events: SummonPortalEvents(placesActor: true))
        #expect(later.arrival == nil)
    }

    @Test func theCreatureComesAfterFourSecondsAtTheLatest() {
        var portal = Self.portal()
        #expect(portal.advance(by: 3.9, events: SummonPortalEvents()).arrival == nil)
        #expect(portal.advance(by: 0.1, events: SummonPortalEvents()).arrival == Self.arrival)
    }

    @Test func aLoadedPortalGoesOnFromItsTime() {
        var portal = SummonPortal(
            artID: 7, holder: .player, sequence: 1, spot: .zero, arrival: Self.arrival, waited: 3
        )
        #expect(portal.advance(by: 0.9, events: SummonPortalEvents()).arrival == nil)
        #expect(portal.advance(by: 0.1, events: SummonPortalEvents()).arrival == Self.arrival)
    }

    @Test func theActorWhoseEffectRanLongestGoes() {
        func summon(_ number: UInt64) -> CommandedActor {
            CommandedActor(
                actor: .generated(number), caster: .player, kind: .summoned, holder: .player,
                sequence: number
            )
        }
        let ages: [UInt64: Float] = [1: 5, 2: 9, 3: 0]
        let byAge = SummonCore.commanding(
            summon(3), in: [summon(1), summon(2)], limit: 2, age: { ages[$0.sequence] }
        )
        #expect(byAge.released == [summon(2)])
        let withoutEffect = SummonCore.commanding(
            summon(3), in: [summon(2), summon(4)], limit: 2, age: { ages[$0.sequence] }
        )
        #expect(withoutEffect.released == [summon(4)])
    }

    @Test func theArtGoesOnItsLastEvent() {
        var portal = Self.portal()
        let step = portal.advance(
            by: 0.1, events: SummonPortalEvents(placesActor: true, hasEnded: true)
        )
        #expect(step.closes)
    }

    @Test func theArtGoesTwoSecondsAfterTheEffect() {
        var portal = Self.portal()
        portal.effectEnded()
        let early = portal.advance(by: 1.9, events: SummonPortalEvents(placesActor: true))
        #expect(early == SummonPortal.Step())
        #expect(portal.advance(by: 0.1, events: SummonPortalEvents()).closes)
    }

    @Test func theClipHoldsTheSummonUntilItEnds() {
        var clips = SummonArrivalClips()
        clips.begin(.generated(1))
        clips.advance(start: { _ in nil }, isTaken: { _ in nil })
        #expect(!clips.holds(.generated(1)))
        clips.advance(start: { _ in true }, isTaken: { _ in nil })
        #expect(clips.holds(.generated(1)))
        clips.advance(start: { _ in true }, isTaken: { _ in true })
        #expect(clips.holds(.generated(1)))
        clips.end(.generated(1))
        #expect(!clips.holds(.generated(1)))
    }

    @Test func aGraphWithoutTheClipLetsTheSummonActAtOnce() {
        var clips = SummonArrivalClips()
        clips.begin(.generated(1))
        clips.advance(start: { _ in true }, isTaken: { _ in nil })
        clips.advance(start: { _ in true }, isTaken: { _ in false })
        #expect(clips.phases.isEmpty)
    }
}
