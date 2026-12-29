// Shouts in the magic menu: Accept equips one, and the unlock key spends a dragon soul
// on its next learned word after a question. See docs/skyrim/magic/shouts.md#magic-menu.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

extension MagicCoordinator.MagicMenu {
    /// The shouts `AddShout` gave, and those with a learned word, by name.
    var menuShouts: [(key: ReferenceKey, shout: ResolvedShout)] {
        let knowledge = coordinator.world.shoutKnowledge
        let voice = coordinator.shoutVoice
        return coordinator.shouts
            .filter { key, shout in
                knowledge.shouts.contains(key)
                    || voice.wordKeys(of: shout)
                    .contains { $0.map(knowledge.knownWords.contains) == true }
            }
            .map { (key: $0.key, shout: $0.value) }
            .sorted { lhs, rhs in
                (lhs.shout.displayName, lhs.key.description)
                    < (rhs.shout.displayName, rhs.key.description)
            }
    }

    public var magicMenuShouts: [MagicMenuSpell] {
        let texts = coordinator.texts.magic
        let equipped = coordinator.world.shoutKnowledge.equipped
        return menuShouts.map {
            var row = MagicMenuSpell(
                name: $0.shout.displayName,
                isReadied: $0.key == equipped, category: texts.menuCategory(
                    of: .voice,
                    magicSkill: nil
                ),
                card: shoutCard(of: $0.shout)
            )
            row.displayObject = $0.shout.menuDisplayObject
            return row
        }
    }

    /// The recharge is that of the last unlocked word, or of the first word with none
    /// unlocked, after the player's Shout Recovery Mult (docs/opensky/unverified-values.md).
    private func shoutCard(of shout: ResolvedShout) -> MagicMenuSpellCard {
        ShoutCards(owner: self).shoutCard(of: shout)
    }

    /// Readies the shout, or takes a readied one off; a shout in progress keeps the old one.
    public func readyShout(at index: Int, texts: GameSettingTexts<ShoutMenuText>) -> String {
        ShoutCards(owner: self).readyShout(at: index, texts: texts)
    }

    /// Nil when the shout has no learned word left to unlock.
    public func shoutUnlockStep(
        at index: Int, texts: GameSettingTexts<ShoutMenuText>
    ) -> ShoutUnlockStep? {
        ShoutCards(owner: self).shoutUnlockStep(at: index, texts: texts)
    }

    public func unlockShout(at index: Int) -> ShoutUnlockReply {
        ShoutCards(owner: self).unlockShout(at: index)
    }
}

extension MagicCoordinator.MagicMenu {
    /// Builds the shout cards and unlocks words of power.
    struct ShoutCards {
        let owner: MagicCoordinator.MagicMenu

        func shoutCard(of shout: ResolvedShout) -> MagicMenuSpellCard {
            let coordinator = owner.coordinator
            let voice = coordinator.shoutVoice
            let unlocked = voice.unlockedWordCount(of: shout)
            let words = shout.words.enumerated().map { index, word in
                MagicMenuShoutWord(
                    dragon: word.dragonName, translation: word.word?.translationText ?? "",
                    isUnlocked: index < unlocked
                )
            }
            let multiplier = ActorValueIdentity.index(named: "Shout Recovery Mult")
                .flatMap { coordinator.effects?.values.value(at: $0, on: .player) } ?? 1
            let recharge = shout.words.indices.contains(max(unlocked, 1) - 1)
                ? ShoutCore.cooldown(
                    recovery: shout.words[max(unlocked, 1) - 1].entry.recoveryTime,
                    multiplier: multiplier
                )
                : 0
            return MagicMenuSpellCard(
                kind: .shout(words: words), effects: shout.descriptionText,
                cost: Int(recharge.rounded())
            )
        }

        func readyShout(at index: Int, texts: GameSettingTexts<ShoutMenuText>) -> String {
            let coordinator = owner.coordinator
            let shouts = owner.menuShouts
            guard shouts.indices.contains(index) else { return "No shout selected." }
            guard coordinator.shoutMachine.isIdle else { return texts[.failShouting] }
            if coordinator.world.shoutKnowledge.equipped == shouts[index].key {
                coordinator.world.changeShoutKnowledge(.clearVoice)
                return "Put away \(shouts[index].shout.displayName)."
            }
            coordinator.shoutReadout.equipShout(shouts[index].key)
            return "Equipped \(shouts[index].shout.displayName)."
        }

        func shoutUnlockStep(
            at index: Int, texts: GameSettingTexts<ShoutMenuText>
        ) -> ShoutUnlockStep? {
            let coordinator = owner.coordinator
            let shouts = owner.menuShouts
            guard shouts.indices.contains(index) else { return nil }
            let shout = shouts[index].shout
            let voice = coordinator.shoutVoice
            let unlocked = voice.unlockedWordCount(of: shout)
            let words = voice.wordKeys(of: shout)
            guard
                words.indices.contains(unlocked), let word = words[unlocked],
                coordinator.world.shoutKnowledge.knownWords.contains(word)
            else { return nil }
            return coordinator.shoutReadout.dragonSouls >= 1
                ? .ask(texts[.confirmSpendSoul]) : .refuse(texts[.failSpendSoul])
        }

        func unlockShout(at index: Int) -> ShoutUnlockReply {
            let coordinator = owner.coordinator
            let shouts = owner.menuShouts
            guard shouts.indices.contains(index) else {
                return ShoutUnlockReply(text: "No shout selected.")
            }
            let outcome = coordinator.shoutReadout.unlockNextWord(of: shouts[index].key)
            guard case let .unlocked(word, soulsLeft, mastered) = outcome else {
                return ShoutUnlockReply(text: "\(outcome)")
            }
            return ShoutUnlockReply(
                text: "Unlocked \(word); \(soulsLeft) dragon souls left.",
                sound: mastered ? ShoutUnlockReply.learnAllSound : ShoutUnlockReply.learnSingleSound
            )
        }
    }
}
