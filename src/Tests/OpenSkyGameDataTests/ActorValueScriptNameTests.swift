@testable import OpenSkyFormatsESM
import Testing

/// The names a script gives an actor value
/// (docs/skyrim/progression/actor-value-names.md#names-in-scripts).
struct ActorValueScriptNameTests {
    @Test func aScriptSpellsTwoSkillsWithTheirOlderNames() {
        #expect(ActorValueIdentity.index(scriptName: "Marksman") == 8)
        #expect(ActorValueIdentity.index(scriptName: "speechcraft") == 17)
        #expect(ActorValueIdentity.index(scriptName: "Archery") == nil)
        #expect(ActorValueIdentity.index(scriptName: "Speech") == nil)
    }

    @Test func otherNamesMatchInAnyCase() {
        #expect(ActorValueIdentity.index(scriptName: "OneHanded") == 6)
        #expect(ActorValueIdentity.index(scriptName: "HEALTH") == 24)
        #expect(ActorValueIdentity.index(scriptName: "Charisma") == nil)
    }

    @Test func resistancesUseTheirScriptSpelling() {
        #expect(
            ActorValueIdentity.index(scriptName: "FireResist")
                == ActorValueIdentity.index(named: "Resist Fire")
        )
        #expect(
            ActorValueIdentity.index(scriptName: "ElectricResist")
                == ActorValueIdentity.index(named: "Resist Shock")
        )
        #expect(ActorValueIdentity.index(scriptName: "FireResist") != nil)
    }

    @Test func skillModifiersFollowTheSkillOrder() {
        #expect(ActorValueIdentity.index(scriptName: "OneHandedMod") == 96)
        #expect(ActorValueIdentity.index(scriptName: "MarksmanMod") == 98)
        #expect(ActorValueIdentity.index(scriptName: "SpeechcraftMod") == 107)
        #expect(ActorValueIdentity.index(scriptName: "EnchantingPowerMod") == 152)
        #expect(ActorValueIdentity.index(scriptName: "HealthMod") == nil)
    }

    @Test func everyValueHasOneScriptName() {
        #expect(ActorValueIdentity.scriptNames.count == ActorValueIdentity.vanillaNames.count)
        let anchors: [String: Int32] = [
            "Enchanting": 23, "Health": 24, "DiseaseResist": 45, "PerceptionCondition": 46,
            "Paralysis": 53, "IgnoreCrippledLimbs": 59, "Fame": 60, "Variable01": 68,
            "WaitingForPlayer": 95, "OneHandedSkillAdvance": 114, "LeftWeaponSpeedMult": 132,
            "OneHandedPowerMod": 135, "DragonRend": 153, "ReflectDamage": 163
        ]
        for (name, index) in anchors {
            #expect(ActorValueIdentity.index(scriptName: name) == index)
            #expect(ActorValueIdentity.scriptName(at: index) == name)
        }
    }

    @Test func noOtherSpellingNamesAValue() {
        let refused = [
            "Heavy Armor", "One-Handed", " Health", "Resist Fire", "ResistFire",
            "CriticalChance", "Unknown 46", ""
        ]
        for name in refused {
            #expect(ActorValueIdentity.index(scriptName: name) == nil)
        }
    }
}
