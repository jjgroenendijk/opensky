// What the player's graph answers a melee world that runs on a real `LocomotionBridge`.

@testable public import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombatInterface
@testable public import OpenSkyPlayer

@MainActor
extension LocomotionBridge {
    public func drawClip(after event: String) -> WeaponDrawClip {
        CombatGraphNames.drawClip(
            isSheathing: event == CombatGraphNames.unequip,
            isTaken: graph?.handledEvent(named: event),
            flag: { graph?.variable(named: $0)?.boolValue }
        )
    }
}
