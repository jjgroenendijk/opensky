// The player at zero health, the fall damage curve, and bleedout recovery.

import Foundation
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import Testing

@Suite("Player death")
struct PlayerDeathTests {
    @Test
    func aPlayerWhoIsNotEssentialDiesAndReloadsAfterTheDelay() {
        var death = PlayerDeath()
        let dead = PlayerHealthSample(points: 0, atZero: .dies)
        #expect(death.advance(by: 0.1, health: dead) == [.die])
        #expect(death.isDead)
        #expect(death.advance(by: 4, health: dead).isEmpty)
        #expect(death.advance(by: 1.5, health: dead) == [.reloadNewestSave])
        #expect(death.advance(by: 1, health: dead).isEmpty)
        death.reset()
        #expect(!death.isDead)
    }

    @Test
    func anEssentialPlayerStandsWhenHealthRisesToOne() {
        var death = PlayerDeath()
        func step(_ points: Float, isHeld: Bool = false) -> [PlayerDeathCommand] {
            death.advance(
                by: 30,
                health: PlayerHealthSample(points: points, atZero: .bleedsOut, isHeld: isHeld)
            )
        }
        #expect(step(-9) == [.enterBleedout])
        #expect(death.isBleedingOut)
        #expect(death.incomingDamageMult == 0)
        #expect(step(0.9).isEmpty, "there is no timer")
        #expect(step(1.5, isHeld: true).isEmpty, "SetNoBleedoutRecovery keeps the player down")
        #expect(step(1.5) == [.leaveBleedout])
        #expect(!death.isBleedingOut)
    }

    @Test
    func aHelplessOrDeferredPlayerDoesNotGoDown() {
        var death = PlayerDeath()
        let spared = death.advance(by: 1, health: .init(points: 0, atZero: .spared))
        let deferred = death.advance(by: 1, health: .init(points: 0, atZero: .deferred))
        #expect(spared == [.spareHealth])
        #expect(deferred.isEmpty)
        #expect(death.phase == .alive)
    }

    @Test
    func fallDamageStartsAboveTheMinimumHeight() {
        let settings = FallDamageSettings.vanilla
        #expect(settings.damage(height: 500, speed: 900, isPlayer: true) == 0)
        #expect(settings.damage(height: 900, speed: 500, isPlayer: true) == 0)
        let damage = settings.damage(height: 900, speed: 900, isPlayer: true)
        #expect(abs(damage - powf(30, 1.45)) < 0.01)
        #expect(settings.damage(height: 900, speed: 900, isPlayer: false) > damage)
    }
}
