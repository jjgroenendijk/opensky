// Billboard nodes turn by their nif.xml mode, and the node animator turns them in a
// mesh so their children follow (docs/skyrim/formats/nif-sequences.md#billboard-nodes).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFBillboardTests {
    private static let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    private static func expectClose(_ got: SIMD3<Float>, _ want: SIMD3<Float>) {
        #expect(simd_length(got - want) < 1e-4, "\(got) != \(want)")
    }

    private static func turned(
        mode: UInt16, rotation: simd_quatf = identity, viewer: NIFBillboard.Viewer
    ) throws -> simd_quatf {
        try #require(NIFBillboard.turn(
            mode: mode, rotation: rotation, origin: .zero, viewer: viewer
        )).rotation
    }

    @Test(arguments: [UInt16(4), 12])
    func aRigidFaceCentreModeTurnsPlusZToTheEyeWithCameraUp(mode: UInt16) throws {
        let viewer = NIFBillboard.Viewer(eye: [100, 0, 0], forward: [0, 1, 0], up: [0, 0, 1])
        let rotation = try Self.turned(mode: mode, viewer: viewer)
        Self.expectClose(rotation.act([0, 0, 1]), [1, 0, 0])
        Self.expectClose(rotation.act([0, 1, 0]), [0, 0, 1])
    }

    @Test(arguments: [UInt16(0), 2])
    func aFaceCameraModeTurnsPlusZAgainstTheViewDirection(mode: UInt16) throws {
        let viewer = NIFBillboard.Viewer(eye: [50, -100, 0], forward: [0, 1, 0], up: [0, 0, 1])
        let rotation = try Self.turned(mode: mode, viewer: viewer)
        Self.expectClose(rotation.act([0, 0, 1]), [0, -1, 0])
    }

    @Test(arguments: [UInt16(0), 3])
    func aMinimisedModeKeepsItsOwnUpDirection(mode: UInt16) throws {
        let viewer = NIFBillboard.Viewer(eye: [100, 0, 0], forward: [-1, 0, 0], up: [0, 0, 1])
        let rotation = try Self.turned(mode: mode, viewer: viewer)
        Self.expectClose(rotation.act([0, 0, 1]), [1, 0, 0])
        Self.expectClose(rotation.act([0, 1, 0]), [0, 1, 0])
        // The shortest turn from +Z would tilt +Y; the game's turn keeps it level.
        let half = Float(0.5).squareRoot()
        let slanted = try Self.turned(mode: mode, viewer: NIFBillboard.Viewer(
            eye: [100, 100, 0], forward: [-half, -half, 0], up: [0, 0, 1]
        ))
        Self.expectClose(slanted.act([0, 0, 1]), [half, half, 0])
        Self.expectClose(slanted.act([0, 1, 0]), [-half, half, 0])
    }

    /// The node's own +Y points at the camera, so the camera's right and up take over.
    @Test(arguments: [UInt16(0), 3])
    func aMinimisedModeSeenAlongItsUpTakesTheCameraAxesReversed(mode: UInt16) throws {
        let viewer = NIFBillboard.Viewer(eye: [0, 100, 0], forward: [0, -1, 0], up: [0, 0, 1])
        let rotation = try Self.turned(mode: mode, viewer: viewer)
        Self.expectClose(rotation.act([1, 0, 0]), [1, 0, 0])
        Self.expectClose(rotation.act([0, 1, 0]), [0, 0, -1])
        Self.expectClose(rotation.act([0, 0, 1]), [0, 1, 0])
    }

    @Test func aFaceCentreModeRestsWhenTheEyeIsOnIt() {
        func turn(_ distance: Float) -> NIFBillboard.Turn? {
            NIFBillboard.turn(
                mode: 3, rotation: Self.identity, origin: .zero,
                viewer: NIFBillboard.Viewer(
                    eye: [distance, 0, 0], forward: [-1, 0, 0], up: [0, 0, 1]
                )
            )
        }
        #expect(turn(0.03) == nil)
        #expect(turn(0.04) != nil)
    }

    /// The camera's up takes the shortest turn to the eye, so it is not level for a node seen
    /// up and to the side. A node behind the camera takes half a turn.
    @Test func aRigidFaceCentreModeCarriesTheCameraUpAlong() throws {
        let third: Float = (1 / 3 as Float).squareRoot()
        let eye = SIMD3<Float>(100, -100, 100)
        let rotation = try Self.turned(mode: 4, viewer: NIFBillboard.Viewer(
            eye: eye, forward: [0, 1, 0], up: [0, 0, 1]
        ))
        Self.expectClose(rotation.act([0, 0, 1]), [third, -third, third])
        let lean = third * third / (1 + third)
        Self.expectClose(rotation.act([0, 1, 0]), [-lean, third, 1 - lean])
        let behind = try Self.turned(mode: 4, viewer: NIFBillboard.Viewer(
            eye: [0, 100, 0], forward: [0, 1, 0], up: [0, 0, 1]
        ))
        Self.expectClose(behind.act([0, 0, 1]), [0, 1, 0])
        Self.expectClose(behind.act([0, 1, 0]), [0, 0, 1])
    }

    @Test func modeNineTurnsLikeModeOneFromItsLowBits() throws {
        let authored = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let viewer = NIFBillboard.Viewer(eye: [0, 100, 50], forward: nil, up: [0, 0, 1])
        let nine = try Self.turned(mode: 9, rotation: authored, viewer: viewer)
        let one = try Self.turned(mode: 1, rotation: authored, viewer: viewer)
        Self.expectClose(nine.act([0, 0, 1]), one.act([0, 0, 1]))
    }

    @Test func rotateAboutUpKeepsTheOwnPlusYAxis() throws {
        // Authored 90 degrees about X, so the node's own +Y is world +Z.
        let authored = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        let viewer = NIFBillboard.Viewer(eye: [0, 100, 50], forward: nil, up: [0, 0, 1])
        let rotation = try Self.turned(mode: 1, rotation: authored, viewer: viewer)
        Self.expectClose(rotation.act([0, 1, 0]), [0, 0, 1])
        Self.expectClose(rotation.act([0, 0, 1]), [0, 1, 0])
    }

    /// Mode 5 drops the authored turn, stays upright, and mirrors the card.
    @Test func bethesdaRotateAboutUpIsAnUprightMirror() throws {
        let turn = try #require(NIFBillboard.turn(
            mode: 5, rotation: simd_quatf(angle: 0.5, axis: [1, 0, 0]), origin: .zero,
            viewer: NIFBillboard.Viewer(eye: [100, 0, 30], forward: nil, up: [0, 0, 1])
        ))
        #expect(turn.scale == -1)
        Self.expectClose(turn.scale * turn.rotation.act([1, 0, 0]), [0, 1, 0])
        Self.expectClose(turn.scale * turn.rotation.act([0, 1, 0]), [1, 0, 0])
        Self.expectClose(turn.scale * turn.rotation.act([0, 0, 1]), [0, 0, 1])
    }

    @Test func anEyeOnTheNodeLeavesItAsAuthored() {
        let viewer = NIFBillboard.Viewer(eye: .zero, forward: nil, up: [0, 0, 1])
        #expect(NIFBillboard.turn(
            mode: 4, rotation: Self.identity, origin: .zero, viewer: viewer
        ) == nil)
    }

    @Test func theViewerMovesIntoTheMeshSpace() {
        let placement = float4x4(columns: (
            [0, 2, 0, 0], [-2, 0, 0, 0], [0, 0, 2, 0], [10, 0, 0, 1]
        ))
        let viewer = NIFBillboard.Viewer(eye: [10, 20, 0], forward: [0, 1, 0], up: [0, 0, 1])
            .local(to: placement)
        Self.expectClose(viewer.eye, [10, 0, 0])
        Self.expectClose(viewer.forward ?? .zero, [1, 0, 0])
        Self.expectClose(viewer.up, [0, 0, 1])
        Self.expectClose(viewer.vertical, [0, 0, 1])
    }

    @Test func theStaticModelDrawsTheShapesUnderABillboard() throws {
        var billboard = NIFFixture.niNode(children: [2])
        billboard.appendUInt16(4)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSFadeNode", NIFFixture.niNode(children: [1])),
            .init("NiBillboardNode", billboard),
            .init("BSTriShape", NIFFixture.staticTriangleShape(shaderPropertyRef: 3)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        #expect(try file.model().meshes.count == 1)
    }

    /// A billboard at x 10 under a root turned 90 degrees about Z; one shape below it at
    /// x 4 in the billboard's frame, and one beside it.
    @Test func aRigidShapeBelowABillboardCarriesTheNodeInItsOwnFrame() throws {
        var billboard = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(translation: [10, 0, 0]), children: [2]
        )
        billboard.appendUInt16(9)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSFadeNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(rotationRows: [0, -1, 0, 1, 0, 0, 0, 0, 1]),
                children: [1, 3]
            )),
            .init("NiBillboardNode", billboard),
            .init("BSTriShape", NIFFixture.staticTriangleShape(
                prefix: NIFFixture.avObjectPrefix(translation: [4, 0, 0]), shaderPropertyRef: 4
            )),
            .init("BSTriShape", NIFFixture.staticTriangleShape(shaderPropertyRef: 4)),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let meshes = try file.model().meshes
        try #require(meshes.count == 2)
        let below = try #require(meshes[0].billboard)
        Self.expectClose(below.pivot, [-4, 0, 0])
        Self.expectClose(below.rotation.act([1, 0, 0]), [1, 0, 0])
        #expect(below.mode == 9)
        #expect(meshes[1].billboard == nil)
    }

    /// A root turned 90 degrees about Z, a billboard at x 10 under it, and a child below.
    private static func animator(mode: UInt16) throws -> NIFNodeAnimator {
        var billboard = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 1, translation: [10, 0, 0]),
            children: [2]
        )
        billboard.appendUInt16(mode)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(
                prefix: NIFFixture.avObjectPrefix(
                    nameIndex: 0, rotationRows: [0, -1, 0, 1, 0, 0, 0, 0, 1]
                ),
                children: [1]
            )),
            .init("NiBillboardNode", billboard),
            .init("NiNode", NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(nameIndex: 2)))
        ], strings: ["Root", "Glow", "Card"]))
        return try NIFNodeAnimator(animation: NIFNodeAnimationDecoder.animation(of: file))
    }

    @Test func theAnimatorTurnsABillboardAndItsChildFollows() throws {
        var animator = try Self.animator(mode: 4)
        #expect(animator.animation.nodes.map(\.billboardMode) == [nil, 4, nil])
        #expect(animator.animation.billboardNodes == [1])
        animator.face(NIFBillboard.Viewer(eye: [100, 10, 0], forward: nil, up: [0, 0, 1]))
        let card = animator.modelTransform(of: 2)
        Self.expectClose(card.translation, [0, 10, 0])
        Self.expectClose(card.rotation.act([0, 0, 1]), [1, 0, 0])
        Self.expectClose(card.rotation.act([0, 1, 0]), [0, 0, 1])
        #expect(animator.locals[1].rotation == Self.identity)
    }

    @Test func theAnimatorMirrorsAnUprightBillboard() throws {
        var animator = try Self.animator(mode: 5)
        animator.face(NIFBillboard.Viewer(eye: [100, 10, 50], forward: nil, up: [0, 0, 1]))
        #expect(animator.modelTransform(of: 2).scale == -1)
    }
}
