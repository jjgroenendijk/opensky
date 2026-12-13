// A projectile runtime whose wall at x = 300 is material 1, and whose impact data set
// 0x400 plays the `IPCT` 0x300 built from `fields` on it.

import Foundation
@testable import OpenSkyAudio
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting

@MainActor
enum ProjectileImpactFixture {
    static func runtime(
        impactFields fields: [(String, Data)]
    ) throws -> (runtime: ProjectileRuntime, world: FakeProjectileWorld) {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: fields))
        let dataSet = ImpactDataSet(
            formID: FormID(0x400), editorID: nil,
            entries: [ImpactDataSet.Entry(material: FormID(1), impact: FormID(0x300))]
        )
        let world = FakeProjectileWorld()
        world.wall = FakeProjectileWorld.Wall(x: 300, reference: FormID(0x20), material: FormID(1))
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        runtime.impacts = MeleeImpactResolver(footsteps: FootstepStore(
            sets: [], footsteps: [], impactDataSets: [dataSet], impacts: [impact]
        ))
        return (runtime, world)
    }
}
