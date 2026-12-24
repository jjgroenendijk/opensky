// One skill use as a simulating system reports it: who acted, the action kind and
// its base experience. The emitter knows nothing about skills, so combat need not
// change when progression does. Amounts follow UESP Skyrim:Leveling (raw damage,
// before armor, or base magicka cost times `Skill Usage Mult`). Unsimulated
// actions emit nothing. See docs/skyrim/progression/skill-advancement.md.

import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM

/// What was done, in the emitting system's own terms.
///
/// A case per *action*, not per skill: the skill is a progression question, and
/// two of these cases cannot answer it on their own — a weapon hit's skill
/// depends on which animation family the weapon belongs to, and an armoured
/// hit's on what the target is wearing.
nonisolated public enum SkillUseAction: Equatable, Sendable {
    /// A landed strike, credited to the skill the weapon's animation family
    /// belongs to. The amount is the weapon's base damage.
    case weaponHit(CombatHandType)
    /// A blow the actor blocked. The amount is the raw damage the block
    /// absorbed.
    case blockedBlow
    /// A landed bash, credited to Block. The amount is the `fShieldBashSkillUseBase`
    /// or `fWeaponBashSkillUseBase` setting.
    case bash
    /// A blow the actor took while wearing armour. The amount is the raw damage
    /// of the strike; `WornArmorProfile` picks the armour skill it credits.
    case armorHit
    /// Magicka spent on an effect, credited to the actor value that effect's
    /// MGEF names as its Magic Skill. The amount is already multiplied by the
    /// effect's `Skill Usage Mult`.
    case spellEffect(skill: Int32)
    /// An item made at a crafting station, credited to the station's `WBDT` skill.
    /// The amount is the made stack's base value.
    case craft(skill: Int32)
    /// A lock picked open or a pick broken, credited to Lockpicking. The amount is the
    /// `fSkillUsageLockPick*` setting for the event.
    case lockpick
    /// A sneak attack that landed, credited to Sneak. The amount is the
    /// `fSneakAttackSkillUsageMelee` setting, or a twelfth of it at range.
    case sneakAttack
    /// Time spent sneaking unseen, credited to Sneak: `fSkillUsageSneakPerSecond` times the
    /// seconds, and the uses for becoming hidden in combat.
    case hidden
    /// An item bought or sold, credited to Speech. The amount is one copy's value.
    case barter
    /// A Persuade, Intimidate, or Bribe that worked, credited to Speech.
    case speechCheck
    /// An item lifted from a living actor unseen, credited to Pickpocket. The amount
    /// is the item's value.
    case pickpocket

    /// The skill this action always credits, or nil for `armorHit`, which depends
    /// on the target's armor. Unarmed, staff, torch and shield strikes credit
    /// nothing (<https://en.uesp.net/wiki/Skyrim:Unarmed_Combat>).
    public var skillIndex: Int32? {
        switch self {
        case let .weaponHit(handType):
            switch handType {
            case .sword, .dagger, .axe, .mace:
                ActorValueIdentity.index(named: "One-Handed")
            case .greatsword, .battleaxe:
                ActorValueIdentity.index(named: "Two-Handed")
            case .bow, .crossbow:
                ActorValueIdentity.index(named: "Archery")
            case .handToHand, .staff, .spell, .shield, .torch:
                nil
            }
        case .blockedBlow, .bash:
            ActorValueIdentity.index(named: "Block")
        case .armorHit:
            nil
        case .lockpick:
            ActorValueIdentity.index(named: "Lockpicking")
        case .sneakAttack, .hidden:
            ActorValueIdentity.index(named: "Sneak")
        case .barter, .speechCheck:
            ActorValueIdentity.index(named: "Speech")
        case .pickpocket:
            ActorValueIdentity.index(named: "Pickpocket")
        case let .spellEffect(skill), let .craft(skill):
            ActorValueIdentity.isSkill(index: skill) ? skill : nil
        }
    }
}

/// How a use happened, as the `EPModSkillUsage_IsAdvanceAction` condition asks. The raw
/// value is the stored parameter (xEdit `wbPlayerActionEnum`).
nonisolated public enum SkillAdvanceAction: Int32, Equatable, Sendable {
    case normalUsage = 0
    case powerAttack = 1
    case bash = 2
    case lockpickSuccess = 3
    case lockpickBroken = 4
}

/// One skill use, from the system that simulated it.
nonisolated public struct SkillUseEvent: Equatable, Sendable {
    /// Who used the skill. Only the player advances: "Advances the progress of
    /// the provided Skill by the given amount (for the player only)"
    /// (<https://ck.uesp.net/wiki/AdvanceSkill_-_Game>), and NPCs in this engine
    /// stay on skills derived from their records.
    public let actor: ReferenceKey
    public let action: SkillUseAction
    /// The action's base experience, per the table quoted in this file's
    /// header. Zero or less is a use that is worth nothing and is dropped.
    public let amount: Float
    public let advanceAction: SkillAdvanceAction
    /// The form the use was made with, such as the spell cast. Nil when the emitter
    /// cannot name one; `EPModSkillUsage_AdvanceObjectHasKeyword` then has no answer.
    public let object: ResolvedFormID?

    public init(
        actor: ReferenceKey,
        action: SkillUseAction,
        amount: Float,
        advanceAction: SkillAdvanceAction = .normalUsage,
        object: ResolvedFormID? = nil
    ) {
        self.actor = actor
        self.action = action
        self.amount = amount
        self.advanceAction = advanceAction
        self.object = object
    }
}

/// What one actor wears, as the armour skills count it: each worn piece with a rating,
/// the body piece twice, and never the shield.
/// A blow rolls 0 to 5; below the light count credits Light Armor, below the total
/// credits Heavy Armor, else nothing (UESP "Skyrim talk:Heavy Armor", "Reverse-engineering").
nonisolated public struct WornArmorProfile: Equatable, Sendable {
    /// The roll's range is 0 up to this, exclusive.
    public static let rollSides = 6

    /// Heavy armour pieces counted; the body piece counts twice.
    public let heavyParts: Int
    public let lightParts: Int

    public static let none = WornArmorProfile(heavyParts: 0, lightParts: 0)

    public init(heavyParts: Int, lightParts: Int) {
        self.heavyParts = max(0, heavyParts)
        self.lightParts = max(0, lightParts)
    }

    /// The armour skill one blow credits for `roll` (0 to 5), or nil when the roll
    /// lands past the covered slots.
    public func creditedSkill(roll: Int) -> Int32? {
        let name: String
        if roll < lightParts {
            name = "Light Armor"
        } else if roll < lightParts + heavyParts {
            name = "Heavy Armor"
        } else {
            return nil
        }
        return ActorValueIdentity.index(named: name)
    }
}

/// How a simulating system reports a skill use. The default does nothing, so test
/// fakes need no empty method; the returned experience lets a test check delivery.
@MainActor
public protocol SkillUseReporting: AnyObject {
    /// Converts one use into skill experience on the acting character.
    ///
    /// - Returns: the skill experience awarded. Zero is the ordinary answer for
    ///   an NPC, for an action no skill claims, and for a session with no
    ///   progression runtime, and is never an error.
    @discardableResult
    func reportSkillUse(_ use: SkillUseEvent) -> Float
}

nonisolated extension SkillUseReporting {
    /// A world with no progression behind it awards nothing, which is what
    /// every acceptance fake wants and what a synthetic scene genuinely is.
    @discardableResult
    public func reportSkillUse(_ use: SkillUseEvent) -> Float {
        0
    }
}
