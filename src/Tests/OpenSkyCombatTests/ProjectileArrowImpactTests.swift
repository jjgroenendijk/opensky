// An arrow plays its bow's impact data set, with that impact's hazard
// (docs/engine/footstep.md).

@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyPhysics
import Testing

@MainActor
struct ProjectileArrowImpactTests {
    @Test func anArrowPlaysItsBowsImpactAndHazard() throws {
        let (runtime, world) = try ProjectileImpactFixture.runtime(impactFields: [
            ("SNAM", ESMFixture.u32(0x501)),
            ("NAM2", ESMFixture.u32(0x500))
        ])
        _ = runtime.fire(ProjectileShot.arrow(
            profile: ProjectileProfile(
                speed: 1000,
                gravityFactor: 0,
                range: 4000,
                collisionRadius: 2
            ),
            damage: ArcheryDamage.resolve(bowDamage: 15, arrowDamage: 0, skill: 0),
            weapon: FormID(0x0001_397E),
            ammunition: FormID(0x0001_397D),
            impactDataSet: FormID(0x400)
        ))
        for _ in 0 ..< 60 {
            _ = runtime.advance(by: 1.0 / 60)
        }
        #expect(world.impactHazards == [FormID(0x500)])
        let played = try #require(world.impacts.first)
        #expect(played.sound == FormID(0x501))
    }
}
