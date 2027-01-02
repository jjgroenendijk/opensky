// The controls of a dead, a bleeding, and a knocked down player.

import OpenSkyScriptingInterface
import Testing

struct FallenControlLocksTests {
    private static func locked(
        isDead: Bool = false, isBleedingOut: Bool = false, isKnockedDown: Bool = false
    ) -> Set<PlayerControlGroup> {
        var locks = PlayerControlLocks(disabled: [.journal])
        locks.lockFallen(
            isDead: isDead, isBleedingOut: isBleedingOut, isKnockedDown: isKnockedDown
        )
        return locks.disabled
    }

    @Test func aPlayerThatLiesCannotMoveOrFight() {
        let down: Set<PlayerControlGroup> = [.journal, .movement, .fighting, .sneaking, .activate]
        #expect(Self.locked() == [.journal])
        #expect(Self.locked(isKnockedDown: true) == down)
        #expect(Self.locked(isBleedingOut: true) == down.union([.camSwitch]))
        #expect(Self.locked(isDead: true) == Set(PlayerControlGroup.allCases))
    }
}
