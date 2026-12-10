// The visual-effect runtime: attach, follow the anchor, expire, the lasting
// de-duplication, the limit, and the membrane alpha envelope.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyRendering
import simd
import Testing

struct VisualEffectRuntimeTests {
    static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x700)
    static let glow = VisualEffectSpec(
        name: "Glow", artModel: "fx/glow.nif", membrane: MembraneLook(fillColor: SIMD3(1, 0, 0))
    )

    @Test func anEffectFollowsItsAnchorAndExpires() {
        var runtime = VisualEffectRuntime()
        let id = runtime.attach(Self.glow, to: .actor(Self.actor), cause: .spellHit, duration: 1)
        var transform = matrix_identity_float4x4
        transform.columns.3 = SIMD4(10, 20, 30, 1)
        let models = runtime.models { $0 == .actor(Self.actor) ? transform : nil }
        #expect(models.map(\.path) == ["fx/glow.nif"])
        #expect(models.first?.transform.columns.3 == SIMD4(10, 20, 30, 1))
        #expect(runtime.membranes { _ in .actor(0x700) }.count == 1)
        #expect(runtime.advance(0.5).isEmpty)
        #expect(runtime.advance(0.6) == [id].compactMap(\.self))
        #expect(runtime.instances.isEmpty)
    }

    @Test func aMatchingMembraneIsReplacedUnlessTheRaceStacksThem() {
        var runtime = VisualEffectRuntime()
        let anchor = EffectAnchor.actor(Self.actor)
        runtime.attach(Self.glow, to: anchor, cause: .spellHit, duration: 4)
        runtime.attach(Self.glow, to: anchor, cause: .spellHit, duration: 4, replacesMembrane: true)
        #expect(runtime.instances.count == 1)
        runtime.attach(Self.glow, to: anchor, cause: .spellHit, duration: 4)
        #expect(runtime.instances.count == 2)
        let other = VisualEffectSpec(
            name: "Frost", artModel: nil, membrane: MembraneLook(fillColor: SIMD3(0, 0, 1))
        )
        runtime.attach(other, to: anchor, cause: .spellHit, duration: 4, replacesMembrane: true)
        #expect(runtime.instances.count == 3)
    }

    @Test func aCameraEffectRidesTheEyeAndTurnsOnlyWhenItInheritsRotation() {
        let camera = VisualEffectRuntime.CameraPose(eye: SIMD3(1, 2, 3), target: SIMD3(11, 2, 3))
        for turning in [true, false] {
            var runtime = VisualEffectRuntime()
            let fog = VisualEffectSpec(
                name: "Fog", artModel: "fx/fog.nif", membrane: nil,
                attachesToCamera: true, inheritsRotation: turning
            )
            runtime.attach(fog, to: .actor(.player), cause: .script, duration: nil)
            let transform = runtime.models(camera: camera) { _ in matrix_identity_float4x4 }
                .first?.transform
            #expect(transform?.columns.3 == SIMD4(1, 2, 3, 1))
            #expect(transform?.columns.1 == (turning ? SIMD4(1, 0, 0, 0) : SIMD4(0, 1, 0, 0)))
            #expect(transform?.columns.2 == SIMD4(0, 0, 1, 0))
        }
    }

    /// +Z runs from the owner's centre to the caster's, every aim; a gone caster keeps the
    /// last turn, and an effect with nothing to face keeps its anchor's turn.
    @Test func aFaceCasterEffectPointsPlusZAtTheCaster() {
        let caster = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x701)
        var runtime = VisualEffectRuntime()
        let art = VisualEffectSpec(name: "Hit", artModel: "fx/hit.nif", membrane: nil)
        runtime.attach(art, to: .actor(Self.actor), cause: .spellHit, duration: nil, facing: caster)
        runtime.attach(art, to: .point(.zero), cause: .spellHit, duration: 1)
        let place = { (_: EffectAnchor) -> float4x4? in
            var matrix = matrix_identity_float4x4
            matrix.columns.3 = SIMD4(1, 2, 3, 1)
            return matrix
        }
        var centres: [ReferenceKey: SIMD3<Float>] = [
            Self.actor: SIMD3(0, 0, 60),
            caster: SIMD3(0, -100, 60)
        ]
        runtime.aim { centres[$0] }
        var models = runtime.models(locate: place)
        #expect(models.first?.transform.columns.2 == SIMD4(0, -1, 0, 0))
        #expect(models.first?.transform.columns.3 == SIMD4(1, 2, 3, 1))
        #expect(models.last?.transform.columns.2 == SIMD4(0, 0, 1, 0))
        centres[caster] = nil
        runtime.aim { centres[$0] }
        models = runtime.models(locate: place)
        #expect(models.first?.transform.columns.2 == SIMD4(0, -1, 0, 0))
        let turn = VisualEffectRuntime.pointing(SIMD3(3, 4, 5))
        #expect(simd_determinant(turn) > 0.999)
        #expect(VisualEffectRuntime.pointing(.zero) == matrix_identity_float3x3)
    }

    @Test func aFacingAnchorPutsPlusYAlongTheShot() {
        let transform = VisualEffectRuntime.facing(SIMD3(5, 6, 7), forward: SIMD3(2, 0, 0))
        #expect(transform.columns.1 == SIMD4(1, 0, 0, 0))
        #expect(transform.columns.2 == SIMD4(0, 0, 1, 0))
        #expect(transform.columns.3 == SIMD4(5, 6, 7, 1))
        #expect(simd_determinant(transform) > 0)
    }

    @Test func anUnplacedAnchorDrawsNothing() {
        var runtime = VisualEffectRuntime()
        runtime.attach(Self.glow, to: .actor(Self.actor), cause: .race, duration: nil)
        #expect(runtime.models { _ in nil }.isEmpty)
        #expect(runtime.membranes { _ in nil }.isEmpty)
    }

    @Test func aLastingEffectIsNotDoubled() {
        var runtime = VisualEffectRuntime()
        let first = runtime.attach(Self.glow, to: .actor(Self.actor), cause: .race, duration: nil)
        let second = runtime.attach(Self.glow, to: .actor(Self.actor), cause: .race, duration: nil)
        #expect(first == second)
        #expect(runtime.instances.count == 1)
        runtime.advance(100)
        #expect(runtime.instances.count == 1)
    }

    @Test func anInvisibleSpecIsRefused() {
        var runtime = VisualEffectRuntime()
        let empty = VisualEffectSpec(name: "Nothing", artModel: nil, membrane: nil)
        #expect(runtime.attach(empty, to: .point(.zero), cause: .debug, duration: 1) == nil)
    }

    @Test func pastTheLimitTheOldestTimedEffectGoes() {
        var runtime = VisualEffectRuntime()
        runtime.attach(Self.glow, to: .actor(Self.actor), cause: .race, duration: nil)
        for index in 0 ..< VisualEffectRuntime.limit {
            runtime.attach(
                Self.glow,
                to: .point(SIMD3(Float(index), 0, 0)),
                cause: .debug,
                duration: 5
            )
        }
        #expect(runtime.instances.count == VisualEffectRuntime.limit)
        #expect(runtime.instances.first?.duration == nil)
        #expect(runtime.instances[1].anchor == .point(SIMD3(1, 0, 0)))
    }

    @Test func removalByCauseAndByAnchor() {
        var runtime = VisualEffectRuntime()
        runtime.attach(Self.glow, to: .actor(Self.actor), cause: .race, duration: nil)
        runtime.attach(Self.glow, to: .point(.zero), cause: .debug, duration: 3)
        runtime.removeAll(cause: .debug)
        #expect(runtime.instances.map(\.cause) == [.race])
        runtime.attach(
            Self.glow, to: .node(Self.actor, "NPC L MagicNode [LMag]"), cause: .casting,
            duration: nil
        )
        runtime.attach(Self.glow, to: .weapon(Self.actor), cause: .enchantment, duration: nil)
        runtime.attach(Self.glow, to: .weapon(.player), cause: .enchantment, duration: nil)
        runtime.detachAll(from: .actor(Self.actor))
        #expect(
            runtime.instances.map(\.anchor) == [.weapon(.player)],
            "a weapon goes with its actor"
        )
    }

    @Test func theAlphaEnvelopeFadesInHoldsAndSettles() {
        var envelope = MembraneAlphaEnvelope()
        envelope.fadeIn = 1
        envelope.full = 1
        envelope.fadeOut = 2
        envelope.fullRatio = 1
        envelope.persistentRatio = 0.5
        #expect(envelope.alpha(at: 0.5) == 0.5)
        #expect(envelope.alpha(at: 1.5) == 1)
        #expect(envelope.alpha(at: 3) == 0.75)
        #expect(envelope.alpha(at: 10) == 0.5)
        #expect(envelope.settleTime == 4)
        #expect(MembraneLook(fillColor: .one, fill: envelope).hitDuration == 4)
    }
}
