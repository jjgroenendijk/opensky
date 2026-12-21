// The skill multiplier on a spell's cost: UESP's ~0.5939 at skill 100 for the player.

import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct SpellCostSettingsTests {
    @Test func skillLowersThePlayersCostAsUESPMeasures() {
        let settings = SpellCostSettings.vanilla
        #expect(settings.skillMultiplier(skill: 0, isPlayer: true) == 1)
        #expect(abs(settings.skillMultiplier(skill: 100, isPlayer: true) - 0.5939) < 0.0005)
        #expect(settings.skillMultiplier(skill: 10000, isPlayer: true) == 0)
    }

    /// 0.5 multiplies the whole bracket, so an NPC pays half at skill 0.
    @Test func anNPCPaysHalfAtNoSkillAndLessWithIt() {
        let settings = SpellCostSettings.vanilla
        #expect(settings.skillMultiplier(skill: 0, isPlayer: false) == 0.5)
        #expect(settings.skillMultiplier(skill: -5, isPlayer: false) == 0.5)
        #expect(abs(settings.skillMultiplier(skill: 25, isPlayer: false) - 0.3232) < 0.0005)
        #expect(abs(settings.skillMultiplier(skill: 50, isPlayer: false) - 0.25) < 0.0005)
        #expect(abs(settings.skillMultiplier(skill: 100, isPlayer: false) - 0.1464) < 0.0005)
        #expect(settings.skillMultiplier(skill: 50.9, isPlayer: false)
            == settings.skillMultiplier(skill: 50, isPlayer: false))
    }

    @Test func skillLowersTheChargeAHitTakes() {
        let settings = SpellCostSettings.vanilla
        #expect(settings.enchantmentMultiplier(skill: 0, isPlayer: true) == 1)
        #expect(abs(settings.enchantmentMultiplier(skill: 100, isPlayer: true) - 0.5939) < 0.0005)
        #expect(settings.enchantmentMultiplier(skill: 250, isPlayer: true)
            == settings.enchantmentMultiplier(skill: 100, isPlayer: true))
        #expect(settings.enchantmentMultiplier(skill: 0, isPlayer: false) == 0.5)
        #expect(abs(settings.enchantmentMultiplier(skill: 100, isPlayer: false) - 0.1464) < 0.0005)
    }

    @Test func theSettingsReplaceTheDefaults() throws {
        let store = try GameSettingFixture.store([
            "fMagicCasterPCSkillCostBase": .float(0),
            "fMagicSkillCostScale": .float(1)
        ])
        let settings = SpellCostSettings.resolve(store: store)
        #expect(settings.skillMultiplier(skill: 100, isPlayer: true) == 1)
        #expect(abs(settings.skillMultiplier(skill: 100, isPlayer: false) - 0.25) < 0.0001)
    }
}
