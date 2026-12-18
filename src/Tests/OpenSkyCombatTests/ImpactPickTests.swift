// The `PlayImpactEffect` pick: the nearer of the static hit and the terrain.

@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

struct ImpactPickTests {
    private let flatGround: (SIMD2<Float>) -> ImpactPickGround? = { _ in
        ImpactPickGround(height: 0, material: FormID(0x10), normal: [0, 0, 1])
    }

    @Test func aDownwardPickMeetsTheGround() {
        let hit = ImpactPick.resolve(
            along: ([5, 6, 100], [0, 0, -2]), length: 512,
            staticHit: nil, terrain: flatGround
        )
        #expect(hit == ImpactPickHit(
            position: [5, 6, 0],
            material: FormID(0x10),
            normal: [0, 0, 1]
        ))
    }

    @Test func aNearerStaticWinsAndAShortPickMisses() {
        let rock = ImpactPickHit(position: [0, 0, 50], material: FormID(0x20), normal: [1, 0, 0])
        #expect(ImpactPick.resolve(
            along: ([0, 0, 100], [0, 0, -1]), length: 512,
            staticHit: (50, rock), terrain: flatGround
        ) == rock)
        #expect(ImpactPick.resolve(
            along: ([0, 0, 100], [0, 0, -1]), length: 20,
            staticHit: nil, terrain: flatGround
        ) == nil)
        #expect(ImpactPick.resolve(
            along: (.zero, .zero), length: 512, staticHit: nil, terrain: flatGround
        ) == nil)
    }
}
