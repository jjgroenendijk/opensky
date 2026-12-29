// Effect graphs hear their actor's animation events: a synthetic graph on an effect takes
// a transition on an event the actor raised, and a graph that does not declare it does not.

import OpenSkyEffects
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import Testing

@MainActor
struct EffectGraphCoordinatorTests {
    private typealias Fixture = EffectGraphFixture

    @Test func anAttachedGraphTakesATransitionOnItsActorsEvent() {
        let (effects, world) = Fixture.running([
            (Fixture.effect(1, on: Fixture.caster), Fixture.graph(events: ["MLh_SpellFire_Event"]))
        ])
        defer { withExtendedLifetime(world) {} }
        #expect(effects.rows.first?.activeState == "Wait")
        effects.deliver("MLh_SpellFire_Event", from: Fixture.caster)
        effects.tick(deltaTime: 0.1)
        let row = effects.rows.first
        #expect(row?.activeState == "Fire")
        #expect(row?.lastEvent == "MLh_SpellFire_Event")
        #expect(row?.takenCount == 1)
    }

    @Test func aGraphThatDoesNotDeclareTheEventIgnoresIt() {
        let (effects, world) = Fixture.running([
            (
                Fixture.effect(1, on: Fixture.caster),
                Fixture.graph(events: ["Voice_SpellFire_Event"])
            )
        ])
        defer { withExtendedLifetime(world) {} }
        effects.deliver("MLh_SpellFire_Event", from: Fixture.caster)
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.first?.activeState == "Wait")
        #expect(effects.rows.first?.lastEvent == nil)
    }

    @Test func theEndEventMarksTheGraphAsEnded() {
        let graph = Fixture.graph(events: ["StopEffect", "EndAnim"])
        let (effects, world) = Fixture.running([(Fixture.effect(1, on: Fixture.caster), graph)])
        defer { withExtendedLifetime(world) {} }
        #expect(effects.status(ofEffect: 1, model: "fx.nif") == .running(ended: false))
        #expect(effects.status(ofEffect: 2, model: "fx.nif") == .noGraph)
        #expect(effects.raise("EndAnim", onEffect: 1))
        effects.skip(0.5, onEffect: 1)
        effects.tick(deltaTime: 0.1)
        effects.tick(deltaTime: 0.1)
        #expect(effects.status(ofEffect: 1, model: "fx.nif") == .running(ended: true))
        #expect(!effects.hasSent("Other", fromEffect: 1))
        #expect(!effects.hasSent("EndAnim", fromEffect: 2))
    }

    @Test func anEventForOneEffectReachesOnlyItsGraph() {
        let (effects, world) = Fixture.running([
            (Fixture.effect(1, on: Fixture.caster), Fixture.graph(events: ["StopEffect"])),
            (Fixture.effect(2, on: Fixture.caster), Fixture.graph(events: ["StopEffect"]))
        ])
        defer { withExtendedLifetime(world) {} }
        #expect(effects.raise("StopEffect", onEffect: 2))
        #expect(!effects.raise("Other", onEffect: 2))
        #expect(!effects.raise("StopEffect", onEffect: 3))
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.map(\.activeState) == ["Wait", "Fire"])
        #expect(effects.rows.map(\.lastEvent) == [nil, "StopEffect"])
    }

    @Test func anotherActorsEventDoesNotReachTheEffect() {
        let (effects, world) = Fixture.running([
            (Fixture.effect(1, on: Fixture.caster), Fixture.graph(events: ["MLh_SpellFire_Event"])),
            (Fixture.effect(2, on: Fixture.other), Fixture.graph(events: ["MLh_SpellFire_Event"]))
        ])
        defer { withExtendedLifetime(world) {} }
        effects.deliver("MLh_SpellFire_Event", from: Fixture.other)
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.map(\.activeState) == ["Wait", "Fire"])
    }

    @Test func anEffectThatEndsDropsItsGraph() {
        let (effects, world) = Fixture.running([
            (Fixture.effect(1, on: Fixture.caster), Fixture.graph(events: ["MLh_SpellFire_Event"]))
        ])
        world.attached = []
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.isEmpty)
    }
}
