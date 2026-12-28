// The pause after an attack that empties Stamina (docs/skyrim/combat/hit-frames.md#stamina).

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ActorValueAttackStaminaTests {
    /// 60 at 5 % a second in combat (x 0.35) regains 1.05 a second. Missing 3.15 waits 3 s, a
    /// cost far above waits 5, and an exact cost does not wait at all.
    @Test(arguments: [(Float(30), Float(0.5)), (63.15, 3), (90, 5), (60, 0)])
    func anAttackThatEmptiesStaminaPausesItForLonger(cost: Float, pause: Float) {
        let runtime = ActorValueRuntime(
            store: WorldStateStore(),
            baselines: ActorValueBaselineResolver(
                fallback: ActorValueBaseline(
                    maximums: ActorValues(health: 100, magicka: 80, stamina: 60),
                    regenPercentPerSecond: ActorValues(health: 0, magicka: 0, stamina: 5)
                )
            )
        )
        let holder = ActorValueHolder(
            key: .generated(1), subject: .actor(base: FormID(0x0001_3BAC))
        )
        let fighting = RegenerationSituation(isInCombat: true, isCasting: false)
        runtime.payAttackStamina(cost, on: holder, situation: fighting)
        #expect(runtime.current(of: holder).stamina == max(0, 60 - cost))
        #expect(abs(runtime.regenerationPause(.stamina, of: holder) - pause) < 0.001)
    }
}
