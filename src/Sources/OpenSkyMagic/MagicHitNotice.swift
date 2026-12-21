// The HUD notices of a landed spell or poison: a target refusing the player's spell, from
// `sMagicEffectResisted` and `sMagicEffectNotApplied`, whose names read swapped against
// their texts, and the player poisoned. See docs/skyrim/magic/active-effects.md#hit-notices.

public import OpenSkyGameData
public import OpenSkyMagicInterface

nonisolated public enum MagicHitNoticeText: String, GameSettingTextKey {
    /// `%s` is the target, then the spell.
    case tooPowerful = "sMagicEffectResisted"
    case resisted = "sMagicEffectNotApplied"
    /// A poison's effect landed on the player, once per dose.
    case poisoned = "sPoisoned"

    public var fallback: String {
        switch self {
        case .tooPowerful: "%s is too powerful for %s."
        case .resisted: "%s resisted %s."
        case .poisoned: "You have been poisoned."
        }
    }

    /// The notices for one target's refusals of a player's spell: one line for each entry a
    /// level cap refused, else one "resisted" line when the target refused every entry.
    /// `isTouch` is an ordinary touch spell, which never shows the "resisted" line.
    public static func notices(
        for refusal: SpellTargetRefusal, names: (target: String, spell: String), isTouch: Bool,
        texts: GameSettingTexts<Self>
    ) -> [String] {
        func line(_ text: Self) -> String {
            SettingTextFormat.fill(texts[text], [names.target, names.spell])
        }
        if refusal.levelCapRefusals > 0 {
            return Array(repeating: line(.tooPowerful), count: refusal.levelCapRefusals)
        }
        return refusal.refusedAll && !isTouch ? [line(.resisted)] : []
    }
}
