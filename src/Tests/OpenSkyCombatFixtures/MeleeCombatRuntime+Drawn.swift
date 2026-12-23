// The player's weapon drawn at once, without the frames of the equip clip.

@testable public import OpenSkyCombat
import OpenSkyCombatInterface

@MainActor
extension MeleeCombatRuntime {
    /// Asks for the weapon, when nothing did yet, and plays the clip's mark.
    public func finishDraw() {
        state.request(sheathing: false)
        handleGraphEvents([CombatGraphNames.weaponDraw])
    }
}
