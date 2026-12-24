// With records loaded, the adapters build their runtimes and read race flags.

import Foundation
@testable import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct CombatRecordsTests {
    private let host = CombatHost()
    private let records = FakeCombatRecords()

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let raceID: UInt32 = 0x200
    private static let clock = { Date(timeIntervalSince1970: 0) }

    init() throws {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.combatRecords = records
        let race = try FakeCombatRecords.race(
            formID: Self.raceID, flags: [.flies, .noWeaponBlood, .noBloodDecal]
        )
        records.actorValueBaselines = FakeCombatRecords.baselines(
            race: race,
            pluginName: "base.esm"
        )
        records.effectRecords = EffectRecordStore(plugins: [])
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeMenuWorld.raceOfResult = FormID(Self.raceID)
    }

    @Test func recordsGiveTheCombatAndRagdollSessionData() {
        let combat = CombatWorldAdapter(game: host).sessions.sessionData()
        #expect(combat?.items == nil)
        #expect(combat?.impacts == nil)
        #expect(RagdollWorldAdapter(game: host).sessionData() != nil)
    }

    @Test func recordsGiveTheEffectsTheirRuntimes() {
        let effects = EffectsWorldAdapter(game: host, now: Self.clock)
        #expect(effects.makeExplosions().debrisPhysics == nil)
        host.audioFileSystem = InMemoryFileSource()
        #expect(effects.makeExplosions().debrisPhysics?.world() != nil)
        _ = effects.bodyImpulses.makeImpulses(world: effects)
        effects.playCollision(BodyCollision(
            body: Self.actor, position: .zero, speedLoss: 1, material: FormID(0x10)
        ))
        #expect(host.fakeCombatWorld.playImpactImpactAtGainCalls.isEmpty)
    }

    @Test func theRaceRecordSaysTheActorFliesAndKeepsWeaponsClean() {
        let combat = CombatWorldAdapter(game: host)
        #expect(combat.actorFlies(Self.actor))
        #expect(!combat.actorIsChild(Self.actor))
        #expect(combat.impactMaterial(of: Self.actor) == nil)
        combat.run([.drewBlood(
            CombatHitRecord(damage: 5, kind: .melee, attacker: .player), target: Self.actor
        )])
        #expect(host.fakeEffects.bloodyWeaponCalls.isEmpty)
    }

    @Test func aCutHeadPlaysTheRacesEffectOnTheBodyForFiveSeconds() throws {
        let race = try FakeCombatRecords.race(
            formID: Self.raceID, flags: [], decapitationEffect: 0x400
        )
        records.actorValueBaselines = FakeCombatRecords.baselines(
            race: race, pluginName: "base.esm"
        )
        host.fakeEffects.recordsValue = try EffectRecordStore(plugins: [
            (name: "base.esm", file: ESMFixture.plugin(records: [
                ESMFixture.record("ARTO", formID: 0x400, data: Data())
            ]))
        ])
        RagdollWorldAdapter(game: host).showDecapitation(of: Self.actor)
        let call = try #require(host.fakeEffects.attachCalls.first)
        #expect(call.key == .plugin(name: "base.esm", objectID: 0x400))
        #expect(call.placement.duration == 5)
        host.fakeEffects.hidesGore = true
        RagdollWorldAdapter(game: host).showDecapitation(of: Self.actor)
        #expect(host.fakeEffects.attachCalls.count == 1, "with gore off the cut shows no blood")
    }

    @Test func aRaceWithNoDecapitationEffectShowsNoBlood() {
        RagdollWorldAdapter(game: host).showDecapitation(of: Self.actor)
        #expect(host.fakeEffects.attachCalls.isEmpty)
    }

    @Test func aMeleeImpactOnAnActorShowsOnThatActor() throws {
        records.actorValueBaselines = try FakeCombatRecords.baselines(
            race: FakeCombatRecords.race(formID: Self.raceID, flags: []), pluginName: "base.esm"
        )
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IPCT", formID: 0x300, data: ESMFixture.field(
                "EDID", ESMFixture.zstring("BladeImpact")
            ))
        ])
        let impact = try Impact(record: ESMFixture.firstRecord(type: "IPCT", in: file))
        let resolved = ResolvedMeleeImpact(sound: FormID(0x10), impact: impact, target: Self.actor)
        CombatWorldAdapter(game: host).run([.playImpact(resolved, at: SIMD3(1, 2, 3))])
        #expect(host.fakeEffects.showImpactCalls.count == 1)
    }

    /// The impact with a model that a hit leaves on an actor of a race with `flags`.
    private func impactOnActor(raceFlags flags: Race.Flags) throws -> Impact? {
        let race = try FakeCombatRecords.race(formID: Self.raceID, flags: flags)
        records.actorValueBaselines = FakeCombatRecords.baselines(
            race: race, pluginName: "base.esm"
        )
        host.fakeEffects.showImpactCalls = []
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IPCT", formID: 0x300, data: ESMFixture.field(
                "MODL", ESMFixture.zstring("Impacts\\Spray.nif")
            ))
        ])
        let impact = try Impact(record: ESMFixture.firstRecord(type: "IPCT", in: file))
        let resolved = ResolvedMeleeImpact(sound: FormID(0x10), impact: impact, target: Self.actor)
        CombatWorldAdapter(game: host).run([.playImpact(resolved, at: .zero)])
        return host.fakeEffects.showImpactCalls.first?.impact
    }

    /// Vanilla spiders and Dwarven machines have only the decal flag, and still show blood.
    @Test func oneBloodFlagAloneChangesNothing() throws {
        for flags in [Race.Flags.noBloodSpray, .noBloodDecal] {
            #expect(try impactOnActor(raceFlags: flags)?.model?.path == "Impacts\\Spray.nif")
            #expect(CombatWorldAdapter(game: host).bleeds(Self.actor, struckBy: .player))
        }
    }

    @Test func theFlagPairAChildAndAFlyingRaceSkipTheBloodStep() throws {
        for flags in [[.noBloodSpray, .noBloodDecal], .child, Race.Flags.flies] {
            #expect(try impactOnActor(raceFlags: flags) == nil)
            #expect(!CombatWorldAdapter(game: host).bleeds(Self.actor, struckBy: .player))
        }
    }

    @Test func theGoreSwitchSkipsTheBloodStep() throws {
        host.fakeEffects.hidesGore = true
        #expect(try impactOnActor(raceFlags: []) == nil)
        #expect(!CombatWorldAdapter(game: host).bleeds(Self.actor, struckBy: .player))
    }

    /// The pair keeps the body clean, not the weapon, and a projectile keeps its own impact.
    @Test func theFlagPairLeavesWeaponBloodAndProjectileImpacts() throws {
        let clean: Race.Flags = [.noBloodSpray, .noBloodDecal]
        let shown = try #require(try impactOnActor(raceFlags: []))
        #expect(try impactOnActor(raceFlags: clean) == nil)
        let combat = CombatWorldAdapter(game: host)
        combat.run([.drewBlood(
            CombatHitRecord(damage: 5, kind: .melee, attacker: .player), target: Self.actor
        )])
        #expect(host.fakeEffects.bloodyWeaponCalls.count == 1)
        host.fakeEffects.showsProjectileMarkResult = true
        var mark = ResolvedMeleeImpact(sound: FormID(0x10), impact: shown, target: Self.actor)
        mark.isProjectileMark = true
        combat.run([.playImpact(mark, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.count == 1)
    }

    /// A body on its way to goo or ash bleeds no more, but it still marks the weapon.
    @Test func aCriticalStageStopsTheBloodOfTheBodyOnly() {
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        host.fakeMenuWorld.raceOfResult = nil
        let combat = CombatWorldAdapter(game: host)
        for stage in 0 ... 4 {
            bridge.scriptedStateResult = ScriptedReferenceState(
                values: [ScriptedStateName.criticalStage: Float(stage)]
            )
            #expect(combat.bleeds(Self.actor, struckBy: .player) == (stage == 0))
        }
        combat.run([.drewBlood(
            CombatHitRecord(damage: 5, kind: .melee, attacker: .player), target: Self.actor
        )])
        #expect(host.fakeEffects.bloodyWeaponCalls == [.player])
    }

    @Test func theSessionInitialisersWorkWithoutAStage() {
        _ = CinematicCameraWorldAdapter(game: host, stage: nil, now: Self.clock)
        _ = EffectsWorldAdapter(game: host, stage: nil, now: Self.clock)
    }
}
