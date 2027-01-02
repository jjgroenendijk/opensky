// Sub-graphs read their actor as the game runs them: shared variables, a script's
// sub-graph event and variable, an effect at a point, and a worn armour addon.

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
@testable import OpenSkyObjectAnimation
import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct EffectGraphSubGraphTests {
    private typealias Fixture = EffectGraphFixture

    private static func actorVariables(speed: Float) -> BehaviorVariableStore {
        BehaviorVariableStore(data: BehaviorFixture.graphData(variables: [
            BehaviorVariableSpec("Speed", .real, speed),
            BehaviorVariableSpec("iActorOnly", .int32, 4)
        ]))
    }

    private static func character(speed: Float, at feet: SIMD3<Float>) -> SubGraphCharacter {
        SubGraphCharacter(
            context: BehaviorCharacterContext(worldPosition: feet),
            variables: actorVariables(speed: speed)
        )
    }

    private static func speed(_ effects: EffectGraphCoordinator, _ id: SubGraphID) -> Float? {
        effects.running[id]?.instance.variable(named: "Speed")?.realValue
    }

    /// The actor's own values are not copied each step: only the three attach values,
    /// once, and a value the sub-graph holds stays its own. The cast strength is a live
    /// channel: the actor graph's own `fCastStrength` is not read.
    @Test func aSubGraphGetsTheAttachValuesOnceAndReadsItsPlacement() {
        let world = FakeEffectWorld()
        world.characters[Fixture.caster] = SubGraphCharacter(
            context: BehaviorCharacterContext(worldPosition: SIMD3(1, 2, 3)),
            variables: BehaviorVariableStore(data: BehaviorFixture.graphData(variables: [
                BehaviorVariableSpec("Speed", .real, 250),
                BehaviorVariableSpec("iRightHandType", .int32, 9),
                BehaviorVariableSpec("iLeftHandType", .int32, 4),
                BehaviorVariableSpec("fCastStrength", .real, 0.5)
            ])),
            castStrength: 0.75
        )
        let graph = Fixture.graph(events: [], variables: [
            BehaviorVariableSpec("Speed", .real, 0),
            BehaviorVariableSpec("bRightHand", .bool, 0),
            BehaviorVariableSpec("bLeftHand", .bool, 1),
            BehaviorVariableSpec("iHandType", .int32, 0),
            BehaviorVariableSpec("fCastStrength", .real, 0)
        ])
        let attachment = AttachedSubGraph(
            id: .effect(1), anchor: .actor(Fixture.caster), name: "FireHand",
            modelPath: "magic\\firehand.nif",
            hand: SubGraphHand(magicNode: "NPC R MagicNode [RMag]")
        )
        let (effects, _) = Fixture.running([(attachment, graph)], world: world)
        #expect(Self.speed(effects, .effect(1)) == 0)
        #expect(graph.variable(named: "bRightHand") == .bool(true))
        #expect(graph.variable(named: "bLeftHand") == .bool(false))
        #expect(graph.variable(named: "iHandType")?.realValue == 9)
        #expect(graph.variable(named: "fCastStrength")?.realValue == 0.75)
        #expect(graph.characterContext.worldPosition == SIMD3(1, 2, 3))
        graph.setVariable(.int(2), named: "iHandType")
        world.characters[Fixture.caster] = SubGraphCharacter(
            context: BehaviorCharacterContext(worldPosition: SIMD3(1, 2, 3)), variables: nil,
            castStrength: 0.25
        )
        effects.tick(deltaTime: 0.1)
        #expect(graph.variable(named: "iHandType")?.realValue == 2)
        #expect(graph.variable(named: "fCastStrength")?.realValue == 0.25)
    }

    /// The owner's variables reach a running sub-graph at every step.
    @Test func aSubGraphGetsItsOwnersVariablesEachStep() {
        let graph = Fixture.graph(events: [], variables: [
            BehaviorVariableSpec("fFlameProjectileLength", .real, 0)
        ])
        var flame = AttachedSubGraph(
            id: .effect(1), anchor: .point(.zero), name: "Flame", modelPath: "magic\\flame.nif"
        )
        flame.variables = ["fFlameProjectileLength": 0.25]
        let (effects, world) = Fixture.running([(flame, graph)])
        #expect(graph.variable(named: "fFlameProjectileLength")?.realValue == 0.25)
        flame.variables = ["fFlameProjectileLength": 0.5]
        world.attached = [flame]
        effects.tick(deltaTime: 0.1)
        #expect(graph.variable(named: "fFlameProjectileLength")?.realValue == 0.5)
    }

    /// The poser hands on the sequences that the effect's graph plays.
    @Test func thePoserReadsTheSequencesOfTheGraph() {
        var table = BehaviorObjectTable()
        let root = table.add(
            BGSGamebryoSequenceGenerator(
                node: BehaviorFixture.nodeHeader("charge"),
                sequence: "mCharge", blendModeFunction: 0, percent: 1, unresolved: []
            ),
            at: 0x100
        )
        let (effects, world) = Fixture.running([(
            Fixture.effect(1, on: Fixture.caster),
            BehaviorFixture.instance(root: root, table: table)
        )])
        defer { withExtendedLifetime(world) {} }
        let poser = EffectModelPoser(
            files: { nil }, meshes: { nil }, graphs: effects,
            makePlayback: { SkinnedPosePlayback(skeleton: $0, pose: $1, models: [$2]) }
        )
        #expect(poser.playedSequences(ofEffect: 1) == [PlayedSequence(name: "mCharge")])
        #expect(poser.playedSequences(ofEffect: 2).isEmpty)
    }

    /// A worn tail reads its actor's two sampled speeds at each step.
    @Test func aTailGraphCopiesTheSampledSpeeds() {
        let actor = BehaviorVariableStore(data: BehaviorFixture.graphData(variables: [
            BehaviorVariableSpec("SpeedSampled", .real, 120),
            BehaviorVariableSpec("HorseSpeedSampled", .real, 0)
        ]))
        let graph = Fixture.graph(events: [], variables: [
            BehaviorVariableSpec("SpeedSampled", .real, 0),
            BehaviorVariableSpec("HorseSpeedSampled", .real, 3)
        ])
        EffectGraphCoordinator.copy(SubGraphNames.tailSpeeds, from: actor, into: graph)
        #expect(graph.variable(named: "SpeedSampled")?.realValue == 120)
        #expect(graph.variable(named: "HorseSpeedSampled")?.realValue == 0)
    }

    @Test func aMagicNodeNamesItsHand() {
        #expect(SubGraphHand(magicNode: "NPC L MagicNode [LMag]") == .left)
        #expect(SubGraphHand(magicNode: "NPC Head [Head]") == nil)
    }

    @Test func scriptSubGraphCallsReachEveryGraphOnTheActor() {
        let world = FakeEffectWorld()
        world.characters[Fixture.caster] = Self.character(speed: 250, at: .zero)
        let spec = [BehaviorVariableSpec("Speed", .real, 0)]
        let (effects, _) = Fixture.running([
            (
                Fixture.effect(1, on: Fixture.caster),
                Fixture.graph(events: ["Start"], variables: spec)
            ),
            (
                Fixture.effect(2, on: Fixture.other),
                Fixture.graph(events: ["Start"], variables: spec)
            )
        ], world: world)
        #expect(effects.deliver("Start", from: Fixture.caster))
        #expect(effects.setSubGraphVariable(7, named: "speed", on: Fixture.caster))
        #expect(!effects.setSubGraphVariable(7, named: "fMissing", on: Fixture.caster))
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.map(\.activeState) == ["Fire", "Wait"])
        #expect(Self.speed(effects, .effect(1)) == 7)
        #expect(Self.speed(effects, .effect(2)) == 0)
    }

    @Test func anEffectAtAPointRunsItsGraphAndHearsNoActor() {
        let point = AttachedSubGraph(
            id: .effect(3), anchor: .point(SIMD3(10, 0, 0)), name: "Explosion",
            modelPath: "magic\\fireballexplosion.nif"
        )
        let graph = Fixture.graph(events: ["Start"])
        let (effects, world) = Fixture.running([(point, graph)])
        effects.deliver("Start", from: Fixture.caster)
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.first?.actor == nil)
        #expect(effects.rows.first?.activeState == "Wait")
        #expect(graph.characterContext.worldPosition == SIMD3(10, 0, 0))
        #expect(world.fired.isEmpty)
    }

    @Test func aWornArmorAddonRunsAsASubGraph() {
        let addon = AttachedSubGraph(
            id: .armorAddon(Fixture.caster, armature: 0x1234), anchor: .actor(Fixture.caster),
            name: "armor\\cloak.nif", modelPath: "armor\\cloak.nif"
        )
        let (effects, world) = Fixture.running([(addon, Fixture.graph(events: ["Start"]))])
        defer { withExtendedLifetime(world) {} }
        #expect(effects.hasSubGraphs(on: Fixture.caster))
        effects.deliver("Start", from: Fixture.caster)
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.first?.id == .armorAddon(Fixture.caster, armature: 0x1234))
        #expect(effects.rows.first?.activeState == "Fire")
    }
}

@MainActor
struct EffectGraphArmorAddonPoseTests {
    private typealias Fixture = EffectGraphFixture
    private static let rest = HKABonePose(
        translation: .zero, rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), scale: .one
    )

    private static func skeleton(_ names: [String], parents: [Int]) -> BehaviorSkeleton {
        BehaviorSkeleton(
            referencePose: names.map { _ in Self.rest },
            parentIndices: parents, boneNames: names
        )
    }

    /// The match is by exact name anywhere in the rig; a missing bone is skipped.
    @Test func eachGraphBoneMovesTheActorBoneOfExactlyItsName() {
        let graph = Self.skeleton(["NPC Pelvis", "TailBone01", "Missing"], parents: [-1, 0, -1])
        let actor = Self.skeleton(
            ["NPC Root", "TailBone01", "tailbone02", "NPC Pelvis"], parents: [-1, 0, 1, 0]
        )
        let map = SubGraphBoneMap(graph: graph, actor: actor)
        #expect(map.pairs.map(\.graph) == [0, 1])
        #expect(map.pairs.map(\.actor) == [3, 1])
    }

    /// A mesh without the controls-base-skeleton flag leaves its actor's bones alone.
    @Test func anAddonWithoutTheFlagMovesNoActorBone() {
        let pose = SkinnedPoseBuffer()
        pose.publish([Self.rest, Self.rest])
        let effects = EffectGraphCoordinator(world: FakeEffectWorld(), files: { nil })
        let addon = AttachedSubGraph(
            id: .armorAddon(Fixture.caster, armature: 1), anchor: .actor(Fixture.caster),
            name: "skin", modelPath: "skin.nif"
        )
        effects.start(
            addon, project: "skin.hkx", instance: Fixture.graph(events: []),
            controlsBaseSkeleton: false
        )
        let entry = effects.running[addon.id]
        let names = ["NPC Pelvis", "TailBone01"]
        entry?.actorRig = SubGraphActorRig(
            skeleton: Self.skeleton(names, parents: [-1, 0]), pose: pose
        )
        entry?.bones = [Self.rest, HKABonePose(
            translation: SIMD3(0, 5, 0), rotation: Self.rest.rotation, scale: .one
        )]
        effects.poseArmorAddons()
        #expect(pose.bones.last?.translation == Self.rest.translation)
    }

    @Test func anAddonGraphsBonesReachItsActorsPoseUntilItEnds() {
        let pose = SkinnedPoseBuffer()
        pose.publish([Self.rest, Self.rest])
        let world = FakeEffectWorld()
        let effects = EffectGraphCoordinator(world: world, files: { nil })
        let addon = AttachedSubGraph(
            id: .armorAddon(Fixture.caster, armature: 1), anchor: .actor(Fixture.caster),
            name: "tail", modelPath: "tail.nif"
        )
        effects.start(addon, project: "tail.hkx", instance: Fixture.graph(events: []))
        let entry = effects.running[addon.id]
        let names = ["NPC Pelvis", "TailBone01"]
        entry?.actorRig = SubGraphActorRig(
            skeleton: Self.skeleton(names, parents: [-1, 0]), pose: pose
        )
        entry?.boneMap = SubGraphBoneMap(
            graph: Self.skeleton(names, parents: [-1, 0]),
            actor: Self.skeleton(names, parents: [-1, 0])
        )
        let moved = HKABonePose(
            translation: SIMD3(0, 5, 0),
            rotation: Self.rest.rotation,
            scale: .one
        )
        entry?.bones = [Self.rest, moved]
        effects.poseArmorAddons()
        #expect(pose.bones.last?.translation == SIMD3(0, 5, 0))
        pose.publish([Self.rest, Self.rest])
        #expect(pose.bones.last?.translation == SIMD3(0, 5, 0))
        // The addon comes off: its graph ends and the actor's own pose returns.
        effects.tick(deltaTime: 0.1)
        pose.publish([Self.rest, Self.rest])
        #expect(pose.bones.last?.translation == Self.rest.translation)
    }
}
