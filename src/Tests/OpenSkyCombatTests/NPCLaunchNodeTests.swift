// Where an NPC's shot starts (docs/skyrim/formats/item-records.md, the launch node paragraph).

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import simd
import Testing

struct NPCLaunchNodeTests {
    @Test func aBoltLeavesTheRightMagicNodeAndAnArrowTheWeaponNode() {
        #expect(NPCLaunchNode.name(for: .crossbow) == "NPC R MagicNode [RMag]")
        #expect(NPCLaunchNode.name(for: .bow) == "Weapon")
        #expect(NPCLaunchNode.name(for: .staff) == "Weapon")
    }

    @Test func withNoNodeAShotStarts96UnitsUp() {
        #expect(NPCLaunchNode.origin(node: nil, feet: SIMD3(1, 2, 3)) == SIMD3(1, 2, 99))
        #expect(NPCLaunchNode.origin(node: SIMD3(5, 5, 5), feet: .zero) == SIMD3(5, 5, 5))
    }
}
