// The effects world runs trap scripts: motion, resets, pushes, effects, and placements.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct EffectsTrapControlTests {
    private let host = CombatHost()
    private let adapter: EffectsWorldAdapter

    private static let trap = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let cell = CellSceneLocation.interior(FormID(0x100))

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        adapter = EffectsWorldAdapter(game: host, now: { Date(timeIntervalSince1970: 0) })
    }

    @Test func aMotionTypeNeedsALoadedCell() {
        #expect(!adapter.setMotionType(.keyframed, of: Self.trap))
        host.fakeStreamer.cellLocationResult = Self.cell
        #expect(adapter.setMotionType(.dynamic, of: Self.trap))
        #expect(adapter.setMotionType(.keyframed, of: Self.trap))
    }

    @Test func aResetWithoutATargetDropsTheMovedPose() {
        #expect(adapter.resetReference(Self.trap, to: nil))
        #expect(adapter.resetReference(Self.trap, to: Self.actor))
        #expect(host.fakeWorldState.resetKindForCalls.map(\.key) == Array(
            repeating: Self.trap, count: 4
        ))
    }

    @Test func aResetToATargetKeepsTheRotationAndScale() {
        let pose = EffectsTrapControlAdapter.resetPose(
            own: ReferenceTransformOverride(
                position: .zero, rotation: SIMD3(0, 0, 1), scale: 2
            ),
            target: ReferenceTransformOverride(
                position: SIMD3(1, 2, 3), rotation: SIMD3(0, 0, 2), scale: 1
            )
        )
        #expect(pose.position == SIMD3(1, 2, 3))
        #expect(pose.rotation == SIMD3(0, 0, 1))
        #expect(pose.scale == 2)
    }

    @Test func withoutRecordsOrABridgeNothingFiresOrSpawns() {
        #expect(!adapter.fireWeapon(Self.trap, from: Self.trap, ammunition: nil))
        #expect(adapter.placeAtMe(Self.trap, at: Self.trap, count: 2) == nil)
        #expect(!adapter.applyImpulse(SIMD3(1, 0, 0), to: Self.trap))
        #expect(!adapter.pushActor(Self.actor, awayFrom: Self.trap, along: nil, speed: 0))
        #expect(!adapter.pushActor(Self.actor, awayFrom: Self.trap, along: nil, speed: 5))
        #expect(!adapter.knockDownActor(Self.actor, awayFrom: Self.trap, magnitude: 1))
    }

    private func attachPile(on hit: ShapeSweepHit?) throws -> [any WorldStateComponent] {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.spawnReferenceOfAtResult = .generated(4)
        host.fakeScripts.bridge = bridge
        host.fakeWorldState.componentResult = ReferenceSpawnState(
            base: FormID(0x1B), location: Self.cell,
            placement: .init(position: SIMD3(10, 20, 100), rotation: SIMD3(0, 0, 0.5))
        )
        host.fakeCombat.sweepProjectileResult = hit
        #expect(adapter.attachAshPile(Self.trap, to: Self.actor) == .generated(4))
        #expect(host.fakeWorldState.setCalls.allSatisfy { $0.key == .generated(4) })
        return host.fakeWorldState.setCalls.map(\.component)
    }

    /// The pile lies on the slope: its own up axis is the normal of the ground.
    @Test func anAshPileLiesFlatOnASlopeAndIsFixed() throws {
        let normal = simd_normalize(SIMD3<Float>(1, 0, 2))
        let written = try attachPile(on: ShapeSweepHit(
            reference: FormID(0), distance: 72, position: SIMD3(10, 20, 60), normal: normal,
            startsOverlapping: false
        ))
        let query = try #require(host.fakeCombat.sweepProjectileCalls.first)
        #expect(query.maximumDistance == 288)
        let spawn = try #require(written.compactMap { $0 as? ReferenceSpawnState }.first)
        #expect(spawn.placement.position == SIMD3(10, 20, 60))
        let turned = MatrixMath.placement(
            position: .zero, rotation: spawn.placement.rotation, scale: 1
        )
        let up = SIMD3(turned.columns.2.x, turned.columns.2.y, turned.columns.2.z)
        #expect(simd_distance(up, normal) < 1e-4)
        #expect(written.compactMap { $0 as? ReferenceMotionType } == [.fixed])
    }

    @Test func anAshPileWithoutGroundStaysAtTheActor() throws {
        let written = try attachPile(on: nil)
        #expect(written.compactMap { $0 as? ReferenceSpawnState }.isEmpty)
        #expect(written.compactMap { $0 as? ReferenceMotionType } == [.fixed])
        host.fakeScripts.bridge = nil
        #expect(adapter.attachAshPile(Self.trap, to: Self.actor) == nil)
    }

    @Test func aPileOnFlatGroundKeepsTheHeading() {
        let flat = EffectsTrapControlAdapter.rotation(fitting: SIMD3(0, 0, 1), heading: 0.5)
        #expect(simd_distance(flat, SIMD3(0, 0, 0.5)) < 1e-4)
        #expect(EffectsTrapControlAdapter.rotation(fitting: .zero, heading: 0.5).z == 0.5)
    }

    @Test func aScriptedDetectionEventReachesPerception() {
        let perception = FakePerceptionRuntimePort()
        host.fakePerception.runtime = perception
        adapter.createDetectionEvent(owner: Self.actor, level: 100, at: SIMD3(1, 2, 3))
        #expect(perception.noteSoundEventCalls.map(\.owner) == [Self.actor])
        #expect(perception.noteSoundEventCalls.map(\.level) == [100])
    }

    /// An owned blast is a detection event at its record's sound level, or Normal.
    @Test func anOwnedExplosionIsADetectionEvent() {
        adapter.noteExplosionSound(owner: Self.actor, level: 0, at: .zero)
        let perception = FakePerceptionRuntimePort()
        perception.settingsValue = .synthetic
        host.fakePerception.runtime = perception
        adapter.noteExplosionSound(owner: Self.actor, level: 0, at: .zero)
        adapter.noteExplosionSound(owner: Self.actor, level: nil, at: SIMD3(1, 2, 3))
        #expect(perception.noteSoundEventCalls.map(\.level) == [100, 50])
    }

    @Test func aStaggerGoesThroughTheMagicWorld() {
        host.fakeMagicWorld.staggerActorResult = true
        #expect(adapter.staggerActor(Self.actor, magnitude: 0.5))
        #expect(host.fakeMagicWorld.staggerActorCalls.map(\.key) == [Self.actor])
    }

    @Test func onlyThePlayerAndLoadedActorsAreAtFullAIDetail() {
        #expect(adapter.isAtFullAIDetail(.player))
        #expect(!adapter.isAtFullAIDetail(Self.actor))
        #expect(host.fakeStreamer.residents.residentActorEntryCalls == [Self.actor])
    }

    @Test func anAreaStaggerSkipsAnActorThatCannotStagger() {
        let loop = FakeCombatLoopRuntimePort()
        host.fakeCombat.loop = loop
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()
        #expect(!adapter.refusesAreaStagger(Self.actor))

        loop.actionFactsResult = ActorActionFacts(isStaggered: true)
        #expect(adapter.refusesAreaStagger(Self.actor))
        loop.actionFactsResult = nil

        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence(isParalysed: true)
        #expect(adapter.refusesAreaStagger(Self.actor))
        host.fakeMagic.archetypeActions.influenceResult = ActorMagicInfluence()

        host.fakeRagdoll.knockdowns.phases[Self.actor] = .down(remaining: 1)
        #expect(adapter.refusesAreaStagger(Self.actor))
        host.fakeRagdoll.knockdowns.phases[Self.actor] = .gettingUp(elapsed: 0, duration: 1)
        #expect(!adapter.refusesAreaStagger(Self.actor))

        host.fakeWorldState.componentResult = ActorDeathState.justDied
        #expect(adapter.refusesAreaStagger(Self.actor))
    }

    @Test func anIncomingStaggerGoesThroughTheMagicWorld() {
        host.fakeMagicWorld.incomingStaggerResult = 0.4
        #expect(adapter.incomingStagger(0.8, on: Self.actor) == 0.4)
        #expect(host.fakeMagicWorld.incomingStaggerCalls.first?.strength == 0.8)
    }

    @Test func effectsAttachAndDetachOnTheActor() {
        host.fakeEffects.attachResult = 1
        host.fakeEffects.detachResult = 1
        #expect(adapter.playEffect(Self.trap, on: Self.actor, duration: 2, facing: nil))
        #expect(adapter.stopEffect(Self.trap, on: Self.actor))
        #expect(host.fakeEffects.attachCalls.count == 1)
        #expect(host.fakeEffects.detachCalls.map(\.key) == [Self.trap])
    }

    @Test func imageSpaceModifiersNeedASession() {
        #expect(!adapter.applyImageSpaceModifier(
            Self.trap,
            strength: 1,
            held: true,
            fadeSeconds: 1
        ))
        adapter.removeImageSpaceModifier(Self.trap, fadeSeconds: 1)
    }

    /// An NPC as the cause is the attacker: the first hit is an assault, with no friendly
    /// hits counted. A thing as the cause is nobody's attack.
    @Test func theCauseOfATrapHitIsItsAttacker() {
        let perception = FakePerceptionRuntimePort()
        host.fakeCombat.combatHostilityResult = .hostile
        host.fakePerception.runtime = perception
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty, "no such actor is loaded")

        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        adapter.noteTrapHit(on: Self.actor, by: Self.actor, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty, "its own trap")
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        host.fakeFactions.reactionResult = .enemy
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        adapter.noteTrapHit(on: Self.actor, by: .player, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.map(\.aggressor)
            == [Self.other, Self.other, .player])
        #expect(host.fakeCrime.reportAssaultCalls.map(\.wasHostile) == [false, true, true])
        #expect(perception.noteAttackCalls == [Self.other, Self.other, .player])
    }

    @Test func anNPCsTrapMakesNoAssaultOnAVictimInAKillMove() {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        host.fakeCombat.isInKillMoveResult = true
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeCombat.isInKillMoveCalls == [Self.actor])
    }

    @Test func aDeadVictimOrOneWithoutAIDoesNotReact() {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero, isDead: true
        )
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        host.fakeAiWorld.isAIDisabledResult = true
        adapter.noteTrapHit(on: Self.actor, by: Self.other, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
    }

    /// A ghost does not react, and the "Non-hostile" weapon in the player's hand makes no enemy.
    @Test func aGhostAndANonHostileWeaponMakeNoAssault() throws {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.actor, feet: .zero
        )
        host.fakeCombat.combatHostilityResult = .neutral
        let bridge = FakePapyrusWorldStateBridgePort()
        host.fakeScripts.bridge = bridge
        bridge.actorFlagsResult = .ghost
        adapter.noteTrapHit(on: Self.actor, by: .player, damage: 5)
        bridge.actorFlagsResult = []
        host.fakeCombat.playerWeaponResult = try Self.nonHostileWeapon()
        adapter.noteTrapHit(on: Self.actor, by: .player, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.isEmpty)
        #expect(host.fakeCrime.noteStrikeWithoutKillerCalls.isEmpty)
        host.fakeCombat.playerWeaponResult = nil
        adapter.noteTrapHit(on: Self.actor, by: .player, damage: 5)
        #expect(host.fakeCrime.reportAssaultCalls.map(\.aggressor) == [.player])
        #expect(host.fakeCrime.noteStrikeWithoutKillerCalls == [Self.actor])
        adapter.noteStrikeWithoutKiller(on: Self.other)
        #expect(host.fakeCrime.noteStrikeWithoutKillerCalls == [Self.actor, Self.other])
    }

    private static func nonHostileWeapon() throws -> Weapon {
        let stats = ESMFixture.field(
            "DATA", InventoryFixture.weaponData(value: 25, weight: 9, damage: 7)
        )
        let use = ESMFixture.field("DNAM", InventoryFixture.weaponDNAM(
            animation: 1, speed: 1, reach: 1, flags: 0, moreFlags: 0x1000
        ))
        return try Weapon(
            record: InventoryFixture.record(
                ESMFixture.record("WEAP", formID: 0x55, data: stats + use)
            ),
            localized: false
        )
    }

    @Test func onlyAnObjectHandsItsCauseToABlast() throws {
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorCauseResult = Self.other
        host.fakeScripts.bridge = bridge
        #expect(adapter.objectCause(of: .player) == nil)
        #expect(adapter.objectCause(of: Self.actor) == nil, "no object with this key is placed")
        host.fakeStreamer.referenceEntryKeyResult = try Self.placedTrap()
        #expect(adapter.objectCause(of: Self.trap) == Self.other)
        #expect(bridge.actorCauseCalls == [Self.trap])
    }

    static func placedTrap() throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let placed = try PlacedReference(record: ESMFixture.parseRecord(
            ESMFixture.record("REFR", formID: 0x30, data: fields)
        ))
        return RuntimeReferenceEntry(
            key: Self.trap, formID: FormID(0x30), isPersistent: true, record: .reference(placed)
        )
    }
}
