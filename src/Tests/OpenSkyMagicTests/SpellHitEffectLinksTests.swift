// One impact sets off one explosion: only the spell's main effect is marked to give it.

@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import Testing

struct SpellHitEffectLinksTests {
    @Test func onlyTheCostliestEffectGivesTheExplosion() throws {
        let file = try SpellStoreFixture.plugin(records: [
            SpellStoreFixture.magicEffect(formID: 0x800, editorID: "Fire", name: "Fire", cost: 5),
            SpellStoreFixture.magicEffect(formID: 0x801, editorID: "Burst", name: "Burst", cost: 1),
            SpellStoreFixture.magicEffect(formID: 0x802, editorID: "Ash", name: "Ash", cost: 5)
        ])
        let store = MagicEffectStore(plugins: [("Base.esm", file)])
        let payload = SpellPayload(
            spell: .player, sourcePlugin: "Base.esm", caster: .player,
            entries: [0x801, 0x800, 0x802].map {
                MagicItemEffect(effect: FormID($0), magnitude: 40, area: 15, duration: 0)
            },
            isHostile: true, ignoresResistance: false, projectile: nil, name: "Fireball"
        )

        let links = store.hitEffectLinks(of: payload)

        #expect(links.map(\SpellHitEffectLinks.isMain) == [false, true, false])
        #expect(links.allSatisfy { $0.explosion != nil && $0.area > 0 })
        #expect(links.allSatisfy { !$0.isGory })
    }
}

/// docs/skyrim/formats/magic-records.md, flag bit 12: Effects Persist keeps the hit shader, art,
/// and
/// sound for the effect's duration; without it they play once.
struct LastingHitEffectTests {
    @Test func onlyAPersistingEffectWithADurationLasts() {
        var links = SpellHitEffectLinks(plugin: "Base.esm", duration: 30)
        #expect(links.lastingSeconds == nil)
        links.persists = true
        #expect(links.lastingSeconds == 30)
        let instant = SpellHitEffectLinks(plugin: "Base.esm", duration: 0)
        var persisting = instant
        persisting.persists = true
        #expect(persisting.lastingSeconds == nil)
    }

    @Test func aLastingSoundEndsAfterItsTimeAndRestartsOnANewHit() {
        var sounds = LastingHitSounds()
        let target = ReferenceKey.generated(7)
        let first = sounds.start(FormID(0x10), on: target, until: .seconds(2))
        #expect(!first)
        let none = sounds.advance(1) { _, _ in false }
        #expect(none.isEmpty)
        let restarted = sounds.start(FormID(0x10), on: target, until: .seconds(2))
        #expect(restarted, "a new hit restarts it")
        let stillNone = sounds.advance(1.5) { _, _ in false }
        #expect(stillNone.isEmpty)
        let ended = sounds.advance(0.5) { _, _ in false }
        #expect(ended.map(\.sound) == [FormID(0x10)])
        #expect(sounds.entries.isEmpty)
    }

    @Test func aLastingSoundFollowsItsActiveEffect() {
        var sounds = LastingHitSounds()
        let effect = ReferenceKey.generated(8)
        sounds.start(FormID(0x10), on: .generated(7), until: .effect(effect))
        let running = sounds.advance(100) { asked, target in
            asked == effect && target == .generated(7)
        }
        #expect(running.isEmpty)
        let ended = sounds.advance(0.1) { _, _ in false }
        #expect(ended.map(\.sound) == [FormID(0x10)])
    }
}
