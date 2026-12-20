// The prisoner carriage's wheels roll on their collision hulls, as in the game
// (docs/skyrim/world/cart-tow-rig.md, "The cart's bodies").

import Foundation
@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
import Testing

struct VehicleWheelRigRealDataTests {
    private static let carriage = "meshes\\furniture\\prisonercarriage\\prisonercarriage01.nif"

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func thePrisonerCarriageWheelsRollOnTheirHulls() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let vfs = VirtualFileSystem(root: root)
        let file = try NIFFile(data: vfs.contents(forPath: Self.carriage))
        let rig = try #require(try VehicleWheelRig(file: file))
        let wheels = zip(rig.radii, rig.isFront).filter { $0.0 > 0 }
        let back = wheels.filter { !$0.1 }.map(\.0)
        let front = wheels.filter(\.1).map(\.0)
        #expect(back.count == 2 && front.count == 2)
        // One turn per about 348 units at the back and 295 at the front.
        for radius in back {
            #expect(abs(2 * .pi * radius - 348) < 3, "back radius \(radius)")
        }
        for radius in front {
            #expect(abs(2 * .pi * radius - 295) < 3, "front radius \(radius)")
        }
    }
}
