// The prisoner carriage's model gives the six bodies and five joints of the tow rig
// (docs/skyrim/world/cart-tow-rig.md, "The cart's bodies").

import Foundation
@testable import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct CartRigRealDataTests {
    private static let carriage = "meshes\\furniture\\prisonercarriage\\prisonercarriage01.nif"

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func thePrisonerCarriageIsACartWithASteeredFrontBar() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let vfs = VirtualFileSystem(root: root)
        let file = try NIFFile(data: vfs.contents(forPath: Self.carriage))
        let cart = try #require(CartRigDefinition(model: file.collisionModel()))
        #expect(cart.bodies.count == 6)
        #expect(cart.joints.count == 5)
        #expect(cart.names[cart.carriage] == "prisonercarriage")
        #expect(cart.bodies.indices.filter(cart.isWheel).count == 4)
        #expect(try CartShafts(file: file) != nil)
        let tip = cart.bodies[cart.frontBar].centerOfMass + cart.shaftTip
        #expect(simd_distance(tip, SIMD3(0, 210, 101.7)) < 0.1)
    }
}
