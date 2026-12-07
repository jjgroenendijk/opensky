// Player movement tuning resolved from GMST game settings. In-code plugin fixtures only.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
import Testing

struct PlayerMovementConfigurationTests {
    @Test
    func movementResolutionUsesValidFloatsAndExplicitFallbacks() throws {
        let file = try GameSettingFixture.plugin(
            editorID: "fMoveCharWalkBase",
            value: 125,
            formID: 1
        )
        let configuration = PlayerMovementConfiguration.resolve(
            store: GameSettingStore(plugins: [("Tuning.esp", file)])
        )
        #expect(configuration.walkSpeed == MovementSetting(value: 125, source: "Tuning.esp"))
        #expect(configuration.runSpeed == MovementSetting(value: 370, source: "engine default"))
        #expect(configuration.stepHeight.value == 31)
    }

    @Test
    func anUprightStepIsThirtyOneTimesTheScaleOrThreeQuartersOfTheRadius() {
        #expect(PlayerMovementConfiguration.uprightStepHeight(scale: 1, radius: 18) == 31)
        #expect(PlayerMovementConfiguration.uprightStepHeight(scale: 2, radius: 18) == 62)
        #expect(PlayerMovementConfiguration.uprightStepHeight(scale: 0.5, radius: 40) == 30)
    }

    @Test
    func steppingChangesOnlyTheStepHeight() {
        let base = PlayerMovementConfiguration.synthetic
        let long = base.stepping(MovementSetting(value: 62.8, source: "test"))
        #expect(long.stepHeight.value == 62.8)
        #expect(long.walkSpeed == base.walkSpeed && long.runSpeed == base.runSpeed)
        #expect(long.sprintSpeed == base.sprintSpeed && long.swimSpeed == base.swimSpeed)
        #expect(long.jumpTakeoffSpeed == base.jumpTakeoffSpeed)
    }

    @Test
    func steppingAndActorsKeepTheStairMaterials() {
        var base = PlayerMovementConfiguration.synthetic
        base.stairMaterials = [FormID(0x123)]
        let stepping = base.stepping(MovementSetting(value: 40, source: "test"))
        #expect(stepping.stairMaterials == [FormID(0x123)])
        #expect(base.forActors.stairMaterials == [FormID(0x123)])
    }
}
