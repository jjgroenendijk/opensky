// The particle systems and the shader values of a placed mesh follow its animation: a sequence
// a script plays, and a behaviour graph (docs/skyrim/animation/object-animation.md).

import Metal
import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTagsTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class ParticleMeshWorld: NodeControllerWorld, ObjectBehaviorWorld {
    var meshes: [CellNodeAnimation] = []
    var objects: [CellAnimatedObject] = []
    var nodeControllerViewer: NIFBillboard.Viewer?

    func residentNodeAnimations() -> [CellNodeAnimation] {
        meshes
    }

    func referenceKey(of reference: UInt32) -> ReferenceKey? {
        .generated(UInt64(reference))
    }

    func nodeSequencePassed(textKey _: String, reference _: UInt32) {}

    func residentAnimatedObjects() -> [CellAnimatedObject] {
        objects
    }

    func objectGraphFired(_: String, from _: UInt32) {}

    func animationWaitFinished(token _: UInt64, fired _: Bool) {}
}

@MainActor
@Suite(
    .tags(.gpu), .unlessPlanSkips(.gpu), .enabled(if: MTLCreateSystemDefaultDevice() != nil)
)
struct MountedParticlesTests {
    private static let clock = ControllerTiming(
        cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: 1
    )

    /// A system below the node `node` of its mesh, which the sequence "Lift" makes brighter.
    private static func playback(below node: String) throws -> ParticlePlayback {
        // A playback holds Metal buffers and draws nothing here, so any device family will do.
        let device = try #require(MTLCreateSystemDefaultDevice())
        var definition = ParticleSystemDefinition(
            name: "Sparks", worldTransform: matrix_identity_float4x4, worldSpace: true,
            maxParticles: 8, emitters: [], modifiers: [], subtextureOffsets: [],
            shaderPropertyRef: -1, alphaPropertyRef: -1, effectShader: nil, alphaProperty: nil,
            controllers: .steady(births: 1)
        )
        definition.ancestorNodes = [node]
        definition.sequenceTracks = [glow]
        return try ParticlePlayback(
            device: device, definition: definition, placementTransform: matrix_identity_float4x4,
            texture: OffscreenRendererFixture.solidTexture(device: device), seed: 1
        )
    }

    /// The emissive multiple goes from 1 to 3 in one second.
    private static let glow = SequenceMaterialTrack(
        sequence: "Lift", slot: 0, track: MaterialAnimation.Track(
            target: .emissiveMultiple,
            clock: ControllerClock(
                cycle: .clamp,
                frequency: 1,
                phase: 0,
                startTime: 0,
                stopTime: 1
            ),
            times: [0, 1], values: [SIMD3(1, 0, 0), SIMD3(3, 0, 0)]
        )
    )

    private static func addOn(below node: String) -> NIFAddOnNode {
        var place = matrix_identity_float4x4
        place.columns.3 = SIMD4(5, 0, 0, 1)
        var addOn = NIFAddOnNode(name: "AddOn", index: 1, transform: place, flags: 0)
        addOn.nodeNames = ["addon", node]
        return addOn
    }

    /// The effect uniforms the next draw of `playback` reads.
    private static func brightness(of playback: ParticlePlayback) -> Float {
        playback.shownLook.baseColorScale
    }

    @Test func aSequenceAScriptPlaysMovesAndPlaysTheParticles() throws {
        let lift = NIFSequence(
            name: "Lift", timing: Self.clock, textKeys: [],
            tracks: [NIFSequenceTrack(target: .node("Wheel"), channel: .transform(
                NIFTransformChannel(translation: [0, 0, 8], rotation: nil, scale: nil, keys: nil)
            ))]
        )
        let rig = try #require(NodeControllerRig(
            animation: NIFNodeAnimationDecoder.animation(
                of: NodeControllerCoordinatorTests.file(flags: 0xC)
            ),
            sequences: [lift]
        ))
        let own = try Self.playback(below: "wheel")
        let added = try Self.playback(below: "elsewhere")
        let materials = try #require(SequenceMaterialDrive(tracks: [Self.glow]))
        let world = ParticleMeshWorld()
        var mesh = CellNodeAnimation(
            reference: 0x10, rig: rig, pose: SkinnedPoseBuffer(),
            placement: matrix_identity_float4x4
        )
        mesh.particles = [
            MountedParticles(playback: own),
            MountedParticles(playback: added, addOn: Self.addOn(below: "wheel"))
        ]
        mesh.materials = materials
        world.meshes = [mesh]
        let nodes = NodeControllerCoordinator(world: world)
        nodes.sync()
        _ = nodes.playGamebryoSequence("Lift", on: 0x10, startOver: true, easeIn: 0)
        nodes.tick(deltaTime: 0.5)
        #expect(simd_distance(own.simulator.placementTransform.columns.3, [0, 0, 8, 1]) < 1e-4)
        #expect(own.simulator.sequences == ["lift"])
        // The add-on stays at its own node, and does not take the sequence of the mesh.
        #expect(simd_distance(added.simulator.placementTransform.columns.3, [5, 0, 8, 1]) < 1e-4)
        #expect(added.simulator.sequences.isEmpty)
        #expect(materials.values(ofSlot: 0)[.emissiveMultiple]?.x == 2)
        #expect(Self.brightness(of: own) == 1)
        own.advance(deltaTime: 0.05, wind: .calm, emissionScale: 1)
        #expect(abs(Self.brightness(of: own) - 1.1) < 1e-4)
        #expect(Self.brightness(of: added) == 1)
    }

    /// A graph moves a bone; the particles below that bone go with it, also when the mesh has
    /// no node controllers of its own.
    @Test func aBehaviourGraphMovesTheParticlesOfItsObject() throws {
        let asset = try BehaviorProjectFixture.asset()
        let bone = try #require(asset.skeleton.boneNames.last?.lowercased())
        let playback = try Self.playback(below: bone)
        let world = ParticleMeshWorld()
        var placement = matrix_identity_float4x4
        placement.columns.3 = SIMD4(100, 0, 0, 1)
        var object = CellAnimatedObject(
            reference: 0x10, asset: asset, pose: SkinnedPoseBuffer(), placement: placement
        )
        object.particles = [MountedParticles(playback: playback)]
        world.objects = [object]
        let objects = ObjectBehaviorCoordinator(world: world, files: { nil })
        objects.sync()
        objects.tick(deltaTime: 0.1)
        let running = try #require(objects.running[0x10])
        let rig = try #require(running.particleRig)
        let deltas = rig.nodeDeltas(rig.bonePoses(graph: running.graphBones, animator: nil))
        let wanted = placement * ParticleSimulator.delta(of: [bone], in: deltas)
        let place = playback.simulator.placementTransform
        #expect(simd_distance(place.columns.3, wanted.columns.3) < 1e-3)
        #expect(place.columns.3.x > 50)
        let row = try #require(objects.rows.first?.particles.first)
        #expect(row == ObjectParticleRow(system: "Sparks", count: 0, opacity: 1, centre: nil))
    }

    /// Any change in a cell builds its objects again. A sequence that ran must not start over.
    @Test func aRebuiltObjectGoesOnWithItsSequence() throws {
        let asset = try BehaviorProjectFixture.asset()
        let world = ParticleMeshWorld()
        world.objects = [CellAnimatedObject(
            reference: 0x10, asset: asset, pose: SkinnedPoseBuffer(),
            placement: matrix_identity_float4x4
        )]
        let objects = ObjectBehaviorCoordinator(world: world, files: { nil })
        objects.sync()
        let running = try #require(objects.running[0x10])
        let opening = [PlayedSequence(name: "Open", weight: 1)]
        running.clocks.play(opening, of: nil, on: &running.animator, deltaTime: 0)
        running.clocks.play(opening, of: nil, on: &running.animator, deltaTime: 2)
        world.objects = [CellAnimatedObject(
            reference: 0x10, asset: asset, pose: SkinnedPoseBuffer(),
            placement: matrix_identity_float4x4
        )]
        objects.sync()
        let now = running.clocks.play(opening, of: nil, on: &running.animator, deltaTime: 0.5)
        #expect(now.map(\.seconds) == [2.5])
    }
}
