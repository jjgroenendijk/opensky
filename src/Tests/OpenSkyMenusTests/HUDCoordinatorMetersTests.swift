// The HUD sends its meters and the enemy bar only when they change.

import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct HUDCoordinatorMetersTests {
    @Test func metersAndTheEnemyBarAreKeptUntilTheyChange() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        let enemy = HUDEnemyHealth(name: "Bandit", health: 0.5)
        hud.publishMeters(ActorValues(repeating: 1), enemy: enemy)
        #expect(hud.publishedEnemy == enemy)
        hud.publishMeters(ActorValues(repeating: 1), enemy: nil)
        #expect(hud.publishedEnemy == nil)
    }

    @Test func questTargetsAreKept() {
        let hud = HUDCoordinator(movies: SWFMovieSource())
        let targets = [QuestCompassTarget(
            reference: .player, position: [1, 0, 0], isDoor: true
        )]
        hud.updateQuestTargets(targets)
        #expect(hud.questTargets == targets)
    }
}
