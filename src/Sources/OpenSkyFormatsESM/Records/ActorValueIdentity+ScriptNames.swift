// The name a Papyrus script uses for each actor value.
// Documented in docs/skyrim/progression/actor-value-names.md.

import Foundation

nonisolated extension ActorValueIdentity {
    /// The game's one script name per actor value, in index order.
    static let scriptNames: [String] = {
        var names = ["Aggression", "Confidence", "Energy", "Morality", "Mood", "Assistance"]
        names += skillScriptNames
        names += attributeScriptNames
        names += skillScriptNames.map { "\($0)Mod" }
        names += skillScriptNames.map { "\($0)SkillAdvance" }
        names += ["LeftWeaponSpeedMult", "DragonSouls", "CombatHealthRegenMult"]
        names += skillScriptNames.map { "\($0)PowerMod" }
        names += [
            "DragonRend", "AttackDamageMult", "HealRateMult", "MagickaRateMult",
            "StaminaRateMult", "WerewolfPerks", "VampirePerks", "GrabActorOffset", "Grabbed",
            "DEPRECATED05", "ReflectDamage"
        ]
        return names
    }()

    /// Indices 24 to 95.
    private static let attributeScriptNames: [String] = [
        "Health", "Magicka", "Stamina", "HealRate", "MagickaRate", "StaminaRate",
        "SpeedMult", "InventoryWeight", "CarryWeight", "CritChance", "MeleeDamage",
        "UnarmedDamage", "Mass", "VoicePoints", "VoiceRate", "DamageResist", "PoisonResist",
        "FireResist", "ElectricResist", "FrostResist", "MagicResist", "DiseaseResist",
        "PerceptionCondition", "EnduranceCondition", "LeftAttackCondition",
        "RightAttackCondition", "LeftMobilityCondition", "RightMobilityCondition",
        "BrainCondition", "Paralysis", "Invisibility", "NightEye", "DetectLifeRange",
        "WaterBreathing", "WaterWalking", "IgnoreCrippledLimbs", "Fame", "Infamy",
        "JumpingBonus", "WardPower", "RightItemCharge", "ArmorPerks", "ShieldPerks",
        "WardDeflection", "Variable01", "Variable02", "Variable03", "Variable04",
        "Variable05", "Variable06", "Variable07", "Variable08", "Variable09", "Variable10",
        "BowSpeedBonus", "FavorActive", "FavorsPerDay", "FavorsPerDayTimer",
        "LeftItemCharge", "AbsorbChance", "Blindness", "WeaponSpeedMult",
        "ShoutRecoveryMult", "BowStaggerBonus", "Telekinesis", "FavorPointsBonus",
        "LastBribedIntimidated", "LastFlattered", "MovementNoiseMult",
        "BypassVendorStolenCheck", "BypassVendorKeywordCheck", "WaitingForPlayer"
    ]

    /// Index of the actor value a script spells `name`. The whole name must match, in any
    /// letter case, and nothing else is ignored.
    public static func index(scriptName name: String) -> Int32? {
        indicesByScriptName[name.lowercased()]
    }

    /// The name a script uses for `index`, or nil outside the table.
    public static func scriptName(at index: Int32) -> String? {
        isVanilla(index: index) ? scriptNames[Int(index)] : nil
    }

    private static let skillScriptNames = [
        "OneHanded", "TwoHanded", "Marksman", "Block", "Smithing", "HeavyArmor",
        "LightArmor", "Pickpocket", "Lockpicking", "Sneak", "Alchemy", "Speechcraft",
        "Alteration", "Conjuration", "Destruction", "Illusion", "Restoration", "Enchanting"
    ]

    private static let indicesByScriptName: [String: Int32] = scriptNames.enumerated()
        .reduce(into: [:]) { table, entry in
            table[entry.element.lowercased()] = Int32(entry.offset)
        }
}
