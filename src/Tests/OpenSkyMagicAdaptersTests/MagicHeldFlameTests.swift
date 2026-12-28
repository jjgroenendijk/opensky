// Where a held flame stands, when it launches, and what one launch carries
// (docs/skyrim/magic/flame-spells.md).

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct MagicHeldFlameTests {
    private let host = MagicHost()
    private let projectiles = FakeProjectileRuntimePort()
    private static let projectile: UInt32 = 0x0800
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let interval: Float = 0.175

    /// A flame `PROJ` of range 768 that launches again every 0.175 s.
    private static func projectileStore(
        kind: Projectile.Kind = .flame
    ) throws -> ItemDefinitionStore {
        var data = Data()
        data.appendUInt16(0)
        data.appendUInt16(kind.rawValue)
        for value in [Float(0), 1000, 768] {
            data.appendUInt32(value.bitPattern)
        }
        data.append(Data(count: 0x50 - data.count))
        data.appendUInt32(interval.bitPattern)
        data.append(Data(count: 0x5C - data.count))
        return try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            ESMFixture.record(
                "PROJ", formID: projectile,
                data: ESMFixture.field("MODL", ESMFixture.zstring("magic\\flame.nif"))
                    + ESMFixture.field("DATA", data)
            )
        ]))
    }

    private static func payload(
        by caster: ReferenceKey = .player, hand: SpellHand? = .right
    ) -> SpellPayload {
        var payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: caster, entries: [], isHostile: true, ignoresResistance: false,
            projectile: FormID(projectile), name: "Flames"
        )
        payload.hand = hand
        return payload
    }

    /// The player's eye is at height 120 and looks along +X.
    private func flames() throws -> MagicHeldMagicAdapter.HeldFlames {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [0, 0, 120], yaw: 0, pitch: 0)
        host.fakeGameSession = session
        host.fakeCombat.items = try Self.projectileStore()
        host.fakeCombat.projectileShooterValue = ProjectileShooter(
            key: .player, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: true, location: nil
        )
        let archery = FakeArcheryRuntimePort()
        archery.projectiles = projectiles
        archery.settings = .synthetic
        host.fakeCombat.archery = archery
        let effects = FakeEffectsPort()
        effects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeEffectsWorld.effects = effects
        return MagicHeldMagicAdapter.HeldFlames(owner: MagicWorldAdapter(game: host).heldMagic)
    }

    /// The dragon as its cell placed it, at the origin.
    private static func standingDragon() throws -> RuntimeReferenceEntry {
        let fields = ESMFixture.field("NAME", ESMFixture.u32(0x1000))
            + ESMFixture.field("DATA", Data(count: 24))
        return try RuntimeReferenceEntry(
            key: dragon, formID: FormID(0x30), isPersistent: false,
            record: .actor(PlacedActor(record: ESMFixture.parseRecord(
                ESMFixture.record("ACHR", formID: 0x30, data: fields)
            )))
        )
    }

    private static func node(at place: SIMD3<Float>, scale: Float = 1) -> float4x4 {
        var node = float4x4(diagonal: SIMD4(scale, scale, scale, 1))
        node.columns.3 = SIMD4(place, 1)
        return node
    }

    @Test func aFlameLaunchesAtOnceThenEveryElevenFramesOfSixtyPerSecond() {
        var timer: Float?
        let launched = (0 ..< 60).filter { _ in
            HeldFlame.launches(&timer, by: 1.0 / 60, interval: Self.interval)
        }
        #expect(launched == [0, 11, 22, 33, 44, 55])
    }

    /// One long update launches once, and the next interval starts in full.
    @Test func aLongUpdateLosesWhatWentBelowZero() {
        var timer: Float? = 0.1
        #expect(HeldFlame.launches(&timer, by: 1, interval: Self.interval))
        #expect(timer == Self.interval)
    }

    @Test(arguments: [SIMD3<Float>(1, 0, 0), SIMD3(0, 0, -1)])
    func threeRaysRingTheMiddleLine(aim: SIMD3<Float>) {
        let directions = HeldFlame.directions(along: aim, turn: 1)
        #expect(directions.count == 4)
        #expect(directions.last == aim)
        for direction in directions.dropLast() {
            #expect(abs(simd_dot(direction, aim) - cos(HeldFlame.ringAngle)) < 0.0001)
        }
        let spacing = simd_distance(directions[0], directions[1])
        #expect(abs(simd_distance(directions[1], directions[2]) - spacing) < 0.0001)
        #expect(abs(simd_distance(directions[2], directions[0]) - spacing) < 0.0001)
    }

    /// The ring is 0.9 of the widest declination variation of the model's emitters.
    @Test func theEmittersSetTheRing() throws {
        let flames = try flames()
        let effects = try #require(host.fakeEffectsWorld.effects as? FakeEffectsPort)
        effects.widestDeclinationVariationResult = 0.2
        let cast = try #require(flames.cast(Self.payload()))
        _ = flames.advance(cast, by: 0.1)
        let rays = try #require(projectiles.launchFlameCalls.first?.rays)
        #expect(rays.count == 4)
        #expect(abs(simd_dot(rays[0], SIMD3(1, 0, 0)) - cos(Float(0.18))) < 0.0001)
        #expect(effects.widestDeclinationVariationCalls == ["magic\\flame.nif"])
    }

    /// The model keeps the length of the last launch until the next one.
    @Test func aFlameShowsTheLengthOfItsLastLaunch() throws {
        let flames = try flames()
        projectiles.launchFlameResult = 0.25
        let cast = try #require(flames.cast(Self.payload()))
        let first = try #require(flames.advance(cast, by: 0.1))
        #expect(first.lengthShare == 0.25)
        #expect(first.model == "magic\\flame.nif")
        projectiles.launchFlameResult = 0.5
        let second = try #require(flames.advance(cast, by: 0.1))
        #expect(second.lengthShare == 0.25)
        #expect(second.instanceID == first.instanceID)
        #expect(flames.advance(cast, by: 0.1)?.lengthShare == 0.5)
        #expect(projectiles.launchFlameCalls.count == 2)
    }

    /// The flame stands at the casting node and points along the player's look.
    @Test func theFlameStandsAtTheCastingNode() throws {
        let flames = try flames()
        host.fakeEffectsWorld.effectBonesResult = [
            SpellHand.right.magicNode: Self.node(at: SIMD3(10, 5, 90), scale: 2)
        ]
        let cast = try #require(flames.cast(Self.payload()))
        let flame = try #require(flames.advance(cast, by: 0.1))
        #expect(flame.position == SIMD3(10, 5, 90))
        #expect(simd_distance(flame.transform.columns.1, SIMD4(1, 0, 0, 0)) < 0.0001)
        let call = try #require(projectiles.launchFlameCalls.first)
        #expect(call.shooter.origin == SIMD3(10, 5, 90))
        #expect(call.shooter.key == .player)
    }

    /// A node that lies on its side gives its heading and pitch, never its roll.
    @Test func anAimFromANodeDropsItsRoll() throws {
        let turn = simd_quatf(angle: 0.5, axis: SIMD3(1, 0, 0))
            * simd_quatf(angle: 1.2, axis: SIMD3(0, 1, 0))
        var node = float4x4(turn) * float4x4(diagonal: SIMD4(2, 2, 2, 1))
        let aim = try #require(HeldFlame.aim(ofNode: node))
        #expect(simd_distance(aim, SIMD3(0, cos(0.5), sin(0.5))) < 1e-4)
        node = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(1, 0, 0)))
        let steep = try #require(HeldFlame.aim(ofNode: node))
        #expect(abs(asin(steep.z) - 89 * Float.pi / 180) < 1e-3)
        #expect(HeldFlame.aim(ofNode: float4x4(diagonal: SIMD4(1, 0, 1, 1))) == nil)
    }

    @Test func aFlameTellsTheWayItGoes() {
        let flame = LiveFlame(
            number: 1, model: "flame.nif",
            transform: float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3(0, 0, 1)))
                * float4x4(diagonal: SIMD4(3, 3, 3, 1)),
            light: nil, lengthShare: 1
        )
        #expect(simd_distance(flame.direction, SIMD3(1, 0, 0)) < 1e-5)
    }

    /// A breath leaves the head node towards the combat target.
    @Test func aBreathLeavesTheHeadTowardsItsTarget() throws {
        let flames = try flames()
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: .zero
        )
        host.fakeCombat.combatActorResult = host.fakeActorWorld.combatActorResult
        host.fakeCombat.meleeAttackerValue = MeleeAttacker(key: .player, feet: .zero, facing: 0)
        host.fakeAIWorld.combatAimPointResult = SIMD3(0, 500, 300)
        host.fakeEffectsWorld.effectBonesResult = [
            MagicCastNode.head: Self.node(at: SIMD3(0, 100, 300))
        ]
        let cast = try #require(flames.cast(Self.payload(by: Self.dragon, hand: nil)))
        let stance = try #require(flames.stance(of: cast.slot))
        #expect(stance.origin == SIMD3(0, 100, 300))
        #expect(simd_distance(stance.aim, SIMD3(0, 1, 0)) < 0.0001)
    }

    /// A flame that a script casts leaves the casting point of its source towards the target
    /// the script named, and along the facing of the source without one.
    @Test func aScriptedFlameAimsAtTheTargetOfItsScript() throws {
        let flames = try flames()
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: .zero, heading: .pi / 2
        )
        host.fakeCombat.combatActorResult = host.fakeActorWorld.combatActorResult
        host.fakeAIWorld.shoutAimPointResult = SIMD3(-400, 300, 200)
        host.fakeStreamer.referenceEntryKeyResult = try Self.standingDragon()
        let scripted = MagicWorldAdapter(game: host).spellDelivery.scripted
        let origin = try #require(scripted.castingPoint(of: Self.dragon))
        #expect(scripted.isLoaded(Self.dragon) && scripted.isLoaded(.player))
        for target in [ReferenceKey.player, nil] {
            let channel = ScriptedChannel(
                source: Self.dragon, target: target, payload: Self.payload(by: Self.dragon),
                held: 0
            )
            let cast = try #require(flames.cast(of: channel))
            #expect(cast.slot == FlameSlot(caster: Self.dragon, hand: nil, isScripted: true))
            projectiles.launchFlameCalls = []
            _ = flames.advance(cast, by: 1)
            let shooter = try #require(projectiles.launchFlameCalls.first?.shooter)
            let aim = target == nil ? ProjectileShooter.headingAim(zRotation: .pi / 2)
                : simd_normalize(SIMD3(-400, 300, 200) - origin)
            #expect(shooter.origin == origin)
            #expect(simd_distance(shooter.aim, aim) < 1e-4)
        }
    }

    /// A scripted beam shows its first bolt at once, and the next one after its interval.
    @Test func aScriptedBeamShowsABoltEveryInterval() throws {
        _ = try flames()
        host.fakeCombat.items = try Self.projectileStore(kind: .beam)
        let effects = try #require(host.fakeEffectsWorld.effects as? FakeEffectsPort)
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.dragon, feet: .zero
        )
        host.fakeCombat.combatActorResult = host.fakeActorWorld.combatActorResult
        host.fakeAIWorld.shoutAimPointResult = SIMD3(0, 400, 200)
        host.fakeStreamer.referenceEntryKeyResult = try Self.standingDragon()
        let held = MagicWorldAdapter(game: host).heldMagic
        for (time, shown) in [(Float(0), 1), (0.1, 1), (0.2, 2)] {
            held.launchHeldBeams([], scripted: [ScriptedChannel(
                source: Self.dragon, target: .player, payload: Self.payload(by: Self.dragon),
                held: time
            )])
            #expect(effects.showBeamCalls.count == shown)
        }
        held.launchHeldBeams([], scripted: [])
        #expect(held.state.beamLaunches.isEmpty)
        #expect(effects.showBeamCalls.allSatisfy { $0.caster == Self.dragon })
    }
}

extension MagicHeldFlameTests {
    /// `RACE` with the flag that aims from the casting node, bit 16 of the flags at 0x20.
    private static func nodeAimingRace() throws -> Race {
        var data = Data(count: 0x20)
        data.appendUInt32(0x0001_0000)
        data.append(Data(count: 128 - data.count))
        return try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x700, data: ESMFixture.field("DATA", data)
            )),
            localized: false
        )
    }

    /// Such a race takes its aim from the turn of the node, without the actor's scale. A node
    /// scaled to nothing has no turn, so the aim at the target counts.
    @Test func aRaceThatAimsFromItsNodeTakesTheTurnOfTheNode() throws {
        let flames = try flames()
        host.fakeEffectsWorld.raceResult = try Self.nodeAimingRace()
        let turn = float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)))
        let slot = FlameSlot(caster: .player, hand: .right)
        host.fakeEffectsWorld.effectBonesResult = [
            SpellHand.right.magicNode: Self.node(at: SIMD3(10, 5, 90), scale: 2) * turn
        ]
        let stance = try #require(flames.stance(of: slot))
        #expect(stance.origin == SIMD3(10, 5, 90))
        #expect(simd_distance(stance.aim, SIMD3(-1, 0, 0)) < 0.0001)
        #expect(abs(simd_length(stance.transform.columns.0) - 1) < 0.0001)
        host.fakeEffectsWorld.effectBonesResult = [
            SpellHand.right.magicNode: Self.node(at: SIMD3(10, 5, 90), scale: 0)
        ]
        #expect(try simd_distance(#require(flames.stance(of: slot)).aim, SIMD3(1, 0, 0)) < 0.0001)
    }

    @Test func aFlattenedNodeOrNoAimGivesNoFlame() throws {
        let flames = try flames()
        host.fakeGameSession = nil
        let cast = try #require(flames.cast(Self.payload()))
        #expect(flames.advance(cast, by: 0.1) == nil)
        #expect(projectiles.launchFlameCalls.isEmpty)
    }

    /// A flame spell hits only through its launches; a spell without a projectile has none.
    @Test func onlyAFlameSpellLaunchesFlames() throws {
        let flames = try flames()
        let adapter = MagicWorldAdapter(game: host)
        #expect(adapter.launchesFlame(Self.payload()))
        let plain = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x601), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: nil, name: "Healing"
        )
        #expect(!adapter.launchesFlame(plain))
        #expect(flames.cast(plain) == nil)
    }

    @Test func aFlameThatIsLetGoIsForgottenAndHidden() throws {
        let flames = try flames()
        let effects = try #require(host.fakeEffectsWorld.effects as? FakeEffectsPort)
        let cast = try #require(flames.cast(Self.payload()))
        _ = flames.advance(cast, by: 0.1)
        #expect(flames.owner.state.flames.count == 1)
        flames.owner.launchHeldFlames([], delta: 0.1)
        #expect(flames.owner.state.flames.isEmpty)
        #expect(effects.showFlamesCalls.last?.isEmpty == true)
    }
}
