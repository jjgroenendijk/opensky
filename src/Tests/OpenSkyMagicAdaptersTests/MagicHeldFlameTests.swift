// A held flame damages the objects in it at every relaunch
// (docs/skyrim/scripting/papyrus-destruction.md#held-flames).

import Foundation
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
import simd
import Testing

@MainActor
struct MagicHeldFlameTests {
    private let host = MagicHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private static let projectile: UInt32 = 0x0800
    private static let barrel = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
    private static let interval: Float = 0.175

    /// A flame `PROJ` of range 768 that launches again every 0.175 s.
    private static func projectileStore() throws -> ItemDefinitionStore {
        var data = Data()
        data.appendUInt16(0)
        data.appendUInt16(Projectile.Kind.flame.rawValue)
        for value in [Float(0), 1000, 768] {
            data.appendUInt32(value.bitPattern)
        }
        data.append(Data(count: 0x50 - data.count))
        data.appendUInt32(interval.bitPattern)
        data.append(Data(count: 0x5C - data.count))
        return try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            ESMFixture.record(
                "PROJ", formID: projectile, data: ESMFixture.field("DATA", data)
            )
        ]))
    }

    private static func payload(damage: Float) -> SpellPayload {
        var payload = SpellPayload(
            spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
            caster: .player, entries: [], isHostile: true, ignoresResistance: false,
            projectile: FormID(projectile), name: "Flames"
        )
        payload.destructionDamage = damage
        return payload
    }

    /// The spell in the hand has no effects: a launch gets its payload as an argument.
    private static func hand() throws -> ConcentratingHand {
        let record = try MagicEffectFixture.record(
            type: "ENCH", formID: 0x900,
            fields: ESMFixture.field("ENIT", EnchantmentFixture.enit(
                cost: 40, flags: 1, castingType: 2, delivery: 2, chargeTime: 0.5
            ))
        )
        return try ConcentratingHand(
            caster: .player, hand: .right,
            spell: ResolvedSpell(
                id: ResolvedFormID(plugin: "base.esm", objectID: 0x900),
                record: .staff(Enchantment(record: record, localized: false)),
                sourcePlugin: "base.esm", effects: [],
                cost: SpellCost.result(
                    isManual: true, authoredCost: 40, total: 40, unresolvedEffects: 0
                )
            ),
            held: 1
        )
    }

    private func flames() throws -> MagicHeldMagicAdapter.HeldFlames {
        let session = FakeGameSessionPort()
        session.freeFlyCameraValue = FreeFlyCamera(position: [0, 0, 120], yaw: 0, pitch: 0)
        host.fakeGameSession = session
        host.fakeCombat.items = try Self.projectileStore()
        host.fakeCombat.sweepProjectileResult = ShapeSweepHit(
            reference: FormID(0x30), distance: 100, position: SIMD3(100, 0, 120),
            normal: SIMD3(-1, 0, 0), startsOverlapping: false, material: nil
        )
        host.fakeScripts.bridge = bridge
        bridge.referenceKeyResult = Self.barrel
        return MagicHeldMagicAdapter.HeldFlames(owner: MagicWorldAdapter(game: host).heldMagic)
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

    /// All four rays hit the barrel, which counts once per launch, with the full magnitude.
    @Test func aLaunchDamagesAnObjectOnceAndTheNextLaunchDamagesItAgain() throws {
        let flames = try flames()
        let effects = host.fakeEffectsWorld
        let hand = try Self.hand()
        let payload = Self.payload(damage: 8)
        flames.launchIfDue(payload, from: hand, delta: 0.1)
        #expect(effects.applyDestructionDamageCalls.map(\.object) == [Self.barrel])
        #expect(effects.applyDestructionDamageCalls.map(\.amount) == [8])
        #expect(effects.applyDestructionDamageCalls.map(\.attacker) == [.player])
        flames.launchIfDue(payload, from: hand, delta: 0.1)
        #expect(effects.applyDestructionDamageCalls.count == 1)
        flames.launchIfDue(payload, from: hand, delta: 0.1)
        #expect(effects.applyDestructionDamageCalls.count == 2)
        #expect(host.fakeCombat.sweepProjectileCalls.count == 8)
        let first = try #require(host.fakeCombat.sweepProjectileCalls.first)
        #expect(simd_distance(first.first, SIMD3(-HeldFlame.startBehind, 0, 120)) < 0.01)
        #expect(abs(first.maximumDistance - 768) < 0.01)
    }

    @Test func aSpellWithoutHealthDamageLaunchesNothingAndALetGoHandIsForgotten() throws {
        let flames = try flames()
        let effects = host.fakeEffectsWorld
        try flames.launchIfDue(Self.payload(damage: 0), from: Self.hand(), delta: 0.1)
        #expect(effects.applyDestructionDamageCalls.isEmpty)
        let slot = CastingLightSlot(caster: .player, hand: .left)
        flames.owner.state.flameTimers[slot] = 1
        try flames.owner.launchHeldFlames([Self.hand()], delta: 0.1)
        #expect(flames.owner.state.flameTimers.isEmpty)
    }
}
