// The struck part of a hit: the race's BPTD part whose node holds the struck hit body, or
// a parent of it. Rules: docs/skyrim/formats/body-parts.md#in-the-game.

import Foundation
@testable import OpenSkyAudio
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct CombatBodyPartsTests {
    private let host = CombatHost()
    private let records = FakeCombatRecords()

    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let raceID: UInt32 = 0x200
    private static let partsID: UInt32 = 0x300

    /// `BPND` with the damage multiplier, then the flags, part type, health percent,
    /// actor value, and to-hit chance bytes, padded to 84.
    private static func nodeData(multiplier: Float, bytes: [UInt8]) -> Data {
        var data = Data()
        data.appendFloat32(multiplier)
        data.append(contentsOf: bytes + [40])
        return data + Data(count: 84 - data.count)
    }

    init() throws {
        var raceData = Data(count: 0x20)
        raceData.appendUInt32(0)
        raceData.append(Data(count: 128 - raceData.count))
        var link = Data()
        link.appendUInt32(Self.partsID)
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record(
                "RACE",
                formID: Self.raceID,
                data: ESMFixture.field("DATA", raceData)
                    + ESMFixture.field("GNAM", link)
            ),
            ESMFixture.record(
                "BPTD",
                formID: Self.partsID,
                data: ESMFixture.field("BPNN", ESMFixture.zstring("NPC Spine"))
                    + ESMFixture.field("BPND", Self.nodeData(
                        multiplier: 1, bytes: [0, 0, 5, 0xFF, 100]
                    ))
                    + ESMFixture.field("BPNN", ESMFixture.zstring("NPC Head"))
                    + ESMFixture.field("BPND", Self.nodeData(
                        multiplier: 2, bytes: [0x48, 1, 10, 25, 100]
                    ))
                    + ESMFixture.field("BPNN", ESMFixture.zstring("NPC Tail"))
                    + ESMFixture.field("BPND", Self.nodeData(
                        multiplier: 1, bytes: [0, 5, 5, 0xFF, 0]
                    ))
            )
        ])
        let race = try Race(
            record: ESMFixture.firstRecord(type: "RACE", in: file),
            localized: false
        )
        host.combatRecords = records
        records.actorValueBaselines = FakeCombatRecords.baselines(
            race: race,
            pluginName: "base.esm"
        )
        records.presentationRecords = PresentationRecordStore(plugins: [("base.esm", file)])
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        host.fakeMenuWorld.raceOfResult = FormID(Self.raceID)
        host.fakeEffectsWorld.effectBonesResult = [
            "npc spine": Self.bone(at: SIMD3(0, 0, 60)),
            "NPC Head": Self.bone(at: SIMD3(0, 0, 120)),
            "NPC Tail": Self.bone(at: SIMD3(0, -40, 40))
        ]
    }

    private static func bone(at position: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }

    /// A race whose short DATA holds no flags 2 word reads as no behaviour flags.
    @Test func aShortRaceDataHasNoBehaviourFlags() {
        let combat = CombatWorldAdapter(game: host)
        #expect(combat.raceBehaviourFlags(of: Self.actor).isEmpty)
    }

    @Test func theStruckBodysNodeGivesThePartAndItsValues() throws {
        let combat = CombatWorldAdapter(game: host)
        host.fakeRagdoll.closestHitNodesResult = ["NPC Head", "NPC Spine"]
        let head = try #require(combat.struckBodyPart(
            of: Self.actor, closestTo: SIMD3(0, 0, 110)
        ))
        #expect(host.fakeRagdoll.closestHitNodesCalls.map(\.key) == [Self.actor])
        #expect(host.fakeRagdoll.closestHitNodesCalls.map(\.point) == [SIMD3(0, 0, 110)])
        #expect(head.partType == 1)
        #expect(head.node == "NPC Head")
        #expect(head.position == SIMD3(0, 0, 120))
        #expect(head.healthPercent == 10)
        #expect(head.actorValue == 25)
        host.fakeRagdoll.closestHitNodesResult = ["NPC L Hand", "NPC Spine"]
        let torso = combat.struckBodyPart(of: Self.actor, closestTo: .zero)
        #expect(torso?.partType == 0)
        #expect(torso?.actorValue == nil)
        host.fakeRagdoll.closestHitNodesResult = ["NPC Tail", "NPC Spine"]
        #expect(combat.struckBodyPart(of: Self.actor, closestTo: .zero) == nil)
        host.fakeRagdoll.closestHitNodesResult = []
        #expect(combat.struckBodyPart(of: Self.actor, closestTo: .zero) == nil)
    }

    @Test func theRagdollFindsTheBodyOnTheLineOfAnArrow() {
        let line = RaySegment(origin: .zero, direction: SIMD3(1, 0, 0), maximumDistance: 512)
        let strike = ActorBodyStrike(position: SIMD3(9, 0, 0), normal: SIMD3(-1, 0, 0))
        host.fakeRagdoll.bodyStrikeResult = strike
        #expect(CombatWorldAdapter(game: host).bodyStrike(on: Self.actor, along: line) == strike)
        #expect(host.fakeRagdoll.bodyStrikeCalls.map(\.key) == [Self.actor])
    }

    @Test func withGoreOffTheActorOnlyPutsOnTheDecapitationArmour() {
        let playback = FakeActorAnimationPlaybackPort()
        playback.decapitationArmour = FormID(0x600)
        host.playbacks[Self.actor] = playback
        let ragdolls = RagdollWorldAdapter(game: host)
        #expect(ragdolls.decapitationCut(of: Self.actor) == .head(node: "NPC Head"))
        host.fakeEffects.hidesGore = true
        #expect(ragdolls.decapitationCut(of: Self.actor) == .armourOnly)
        playback.decapitationArmour = nil
        #expect(ragdolls.decapitationCut(of: Self.actor) == nil)
    }

    @Test func aMarkOfAProjectileKeepsItsModelFarFromTheCamera() throws {
        let combat = CombatWorldAdapter(game: host)
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IPCT", formID: 0x300, data: Data())
        ])
        var impact = try ResolvedMeleeImpact(
            sound: FormID(0x10),
            impact: Impact(record: ESMFixture.firstRecord(type: "IPCT", in: file))
        )
        impact.isProjectileMark = true
        host.fakeEffects.showsProjectileMarkResult = false
        combat.run([.playImpact(impact, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.count == 1)
        host.fakeEffects.showsProjectileMarkResult = true
        combat.run([.playImpact(impact, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.count == 2)
    }

    /// An arrow in an actor shows the blood of the hit: no distance holds the decal back, and
    /// the player's own is forced.
    @Test func anArrowInAnActorLeavesBloodInsteadOfAMark() throws {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: [
            ("DNAM", ESMFixture.u32(0x500))
        ]))
        records.footstepStore = FootstepStore(
            sets: [], footsteps: [], impactDataSets: [], impacts: [impact],
            textureSets: [TextureSet(
                formID: FormID(0x500), diffusePath: "blood.dds",
                decal: DecalData(width: 8 ... 8, height: 8 ... 8)
            )]
        )
        host.combatRecords = records
        var shot = ResolvedMeleeImpact(sound: FormID(0x10), impact: impact, target: Self.actor)
        shot.isProjectileMark = true
        shot.isWeaponShot = true
        for attacker in [ReferenceKey.player, Self.actor] {
            shot.attacker = attacker
            CombatWorldAdapter(game: host).run([.playImpact(shot, at: .zero)])
        }
        #expect(host.fakeEffects.showImpactCalls.map { $0.decal?.isLeftOut } == [false, false])
        #expect(host.fakeEffects.showImpactCalls.map { $0.decal?.isForced } == [true, false])
        shot.isWeaponShot = false
        CombatWorldAdapter(game: host).run([.playImpact(shot, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.last?.decal?.isLeftOut == true)
        host.fakeEffects.hidesGore = true
        CombatWorldAdapter(game: host).run([.playImpact(shot, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.count == 4, "a spell's mark is no blood")
        shot.isWeaponShot = true
        CombatWorldAdapter(game: host).run([.playImpact(shot, at: .zero)])
        #expect(host.fakeEffects.showImpactCalls.count == 4)
    }

    @Test func withoutActorValuesALimbTakesNothingAndNoDecalNeedsAStore() throws {
        let combat = CombatWorldAdapter(game: host)
        #expect(combat.baseActorValue(at: 24, of: Self.actor) == nil)
        combat.damageActorValue(at: 25, by: 10, of: Self.actor)
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IPCT", formID: 0x300, data: Data())
        ])
        let impact = try Impact(record: ESMFixture.firstRecord(type: "IPCT", in: file))
        combat.run([.placeBloodDecal(impact, at: .zero, normal: SIMD3(0, 0, 1))])
        #expect(host.fakeEffects.placeImpactDecalCalls.isEmpty)
    }

    @Test func theGroundHitFollowsTheLandUnderTheRay() throws {
        let combat = CombatWorldAdapter(game: host)
        host.fakeStreamer.collision.sampleTerrainResult = TerrainGroundSample(
            height: 0,
            normal: SIMD3(0, 0, 1)
        )
        let hit = try #require(combat.movement.groundHit(
            from: SIMD3(0, 0, 40), along: SIMD3(0, 0, -1), within: 512
        ))
        #expect(abs(hit.position.z) < 0.1)
        #expect(abs(hit.distance - 40) < 0.1)
    }

    /// An AI archer's arrow leaves the posed `Weapon` node, whatever its case.
    @Test func anArrowLeavesThePosedWeaponNode() {
        let combat = CombatWorldAdapter(game: host)
        #expect(combat.launchNodePoint(of: Self.actor, named: NPCLaunchNode.weapon) == nil)
        host.fakeEffectsWorld.effectBonesResult["WEAPON"] = Self.bone(at: SIMD3(10, 20, 100))
        #expect(
            combat.launchNodePoint(of: Self.actor, named: NPCLaunchNode.weapon)
                == SIMD3(10, 20, 100)
        )
    }
}

extension CombatBodyPartsTests {
    @Test func aPartTypeNamesItsNode() {
        let combat = CombatWorldAdapter(game: host)
        #expect(combat.bodyPartNode(of: Self.actor, type: 1) == "NPC Head")
        #expect(combat.bodyPartNode(of: Self.actor, type: 0) == "NPC Spine")
        #expect(combat.bodyPartNode(of: Self.actor, type: 9) == nil)
    }
}
