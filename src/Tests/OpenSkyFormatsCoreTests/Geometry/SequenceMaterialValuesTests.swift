// What running sequences write into a material
// (docs/skyrim/animation/object-animation.md#blended-sequences).

@testable import OpenSkyFormatsCore
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct SequenceMaterialValuesTests {
    private static func track(
        _ sequence: String, slot: Int = 0, from start: Float, to end: Float
    ) -> SequenceMaterialTrack {
        SequenceMaterialTrack(sequence: sequence, slot: slot, track: MaterialAnimation.Track(
            target: .alpha,
            clock: ControllerClock(
                cycle: .clamp,
                frequency: 1,
                phase: 0,
                startTime: 0,
                stopTime: 1
            ),
            times: [0, 1], values: [SIMD3(start, 0, 0), SIMD3(end, 0, 0)]
        ))
    }

    /// The only writer of a value sets it in full, whatever its weight.
    @Test func aLoneWriterSetsItsValueInFull() {
        var values = SequenceMaterialValues(tracks: [Self.track("Long", from: 0, to: 1)])
        values.play([
            RunningSequence(name: "LONG", seconds: 0.5, weight: 0.25),
            RunningSequence(name: "short", seconds: 0.5, weight: 0.75)
        ])
        #expect(values.values[0]?[.alpha]?.x == 0.5)
    }

    @Test func twoWritersShareAValueByWeight() throws {
        var values = SequenceMaterialValues(tracks: [
            Self.track("Long", from: 1, to: 1), Self.track("Short", from: 0, to: 0)
        ])
        values.play([
            RunningSequence(name: "Long", seconds: 0, weight: 0.25),
            RunningSequence(name: "Short", seconds: 0, weight: 0.75)
        ])
        let alpha = try #require(values.values[0]?[.alpha]?.x)
        #expect(abs(alpha - 0.25) < 1e-5)
    }

    @Test func aValueStaysUntilTheCopyStartsAgain() {
        var values = SequenceMaterialValues(tracks: [Self.track("Fade", slot: 2, from: 1, to: 0)])
        values.play([RunningSequence(name: "Fade", seconds: 1)])
        values.play([])
        values.play([RunningSequence(name: "Other", seconds: 1)])
        #expect(values.values[2]?[.alpha]?.x == 0)
        #expect(values.values[0] == nil)
        values.reset()
        #expect(values.values.isEmpty)
    }

    /// A placed object with its own texture set keeps the keys of the shape's old material.
    @Test func aRetexturedShapeKeepsItsKeysAndItsAnimation() throws {
        let old = Self.track("Glow", from: 0, to: 1)
        let material = Material(
            diffuseTexture: "old.dds", normalTexture: nil, uvOffset: .zero, uvScale: .one,
            alpha: 1, glossiness: 80, specularColor: .one, specularStrength: 1,
            doubleSided: false, alphaBlend: false, alphaTestThreshold: nil,
            animation: MaterialAnimation(tracks: [old.track])
        )
        let mesh = Mesh(
            name: "Rock", transform: matrix_identity_float4x4, positions: [.zero], normals: [],
            tangents: [], bitangents: [], uvs: [], colors: [], indices: [], materialSlot: 0
        )
        var model = Model(meshes: [mesh], materials: [material], skippedShapeCount: 0)
        model.sequenceTracks = [old]
        let whole = ModelSurfaceOverride(diffuseTexture: "new.dds", normalTexture: nil, tint: nil)
            .applied(to: model)
        #expect(whole.materials[0].animation == material.animation)
        let shape = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            shapes: [ModelSurfaceOverride.ShapeTextures(
                shapeName: "Rock", diffuseTexture: "new.dds", normalTexture: nil
            )]
        ).applied(to: model)
        let slot = try #require(shape.meshes.first?.materialSlot)
        #expect(shape.materials[slot].animation == material.animation)
        #expect(shape.sequenceTracks.contains { $0.slot == slot })
    }

    @Test func theDrivenValuesReplaceTheMaterialsOwn() {
        let material = Material(
            diffuseTexture: nil, normalTexture: nil, uvOffset: SIMD2(1, 2), uvScale: SIMD2(1, 1),
            alpha: 1, glossiness: 80, specularColor: .one, specularStrength: 1,
            doubleSided: false, alphaBlend: true, alphaTestThreshold: nil
        )
        let driven = material.driven(by: [.uOffset: SIMD3(5, 0, 0), .alpha: SIMD3(0.25, 0, 0)])
        #expect(driven.uvOffset == SIMD2(5, 2))
        #expect(driven.alpha == 0.25)
        #expect(driven.glossiness == 80)
    }
}
