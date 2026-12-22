// The use-key presses an actor or a piece of furniture refuses, with a notice or silently
// (docs/skyrim/world/interaction.md#refused-activations).

import OpenSkyGameData
@testable import OpenSkyInventory
import OpenSkyWorldInterface
import Testing

struct ActivationRefusalRuleTests {
    private let texts = GameSettingTexts<ActivationRefusalText>.vanilla

    private func actor(
        _ edit: (inout ActorActivationState) -> Void
    ) -> ActivationRefusal? {
        var state = ActorActivationState()
        edit(&state)
        return ActivationRefusalRule.refusal(ActivationFacts(actor: state), texts: texts)
    }

    private func furniture(
        _ edit: (inout FurnitureActivationState) -> Void
    ) -> ActivationRefusal? {
        var state = FurnitureActivationState()
        edit(&state)
        return ActivationRefusalRule.refusal(ActivationFacts(furniture: state), texts: texts)
    }

    @Test func onlyASceneNamesTheRefusalOfAnActor() {
        #expect(actor { _ in } == nil)
        #expect(actor { $0.sceneBlocks = true } == .notice("This person is busy."))
        #expect(actor { $0.isUnconscious = true } == .refusedUse)
        #expect(actor { $0.isParalysed = true } == .refusedUse)
        #expect(actor { $0.isFleeing = true } == .refusedUse)
        #expect(actor { $0.isInCombat = true } == .refusedUse)
        #expect(actor { $0.isBleedingOut = true } == .refusedUse)
        #expect(actor { $0.isChangingSeat = true } == .refusedUse)
        #expect(actor { $0.isReanimated = true } == .refusedUse)
    }

    @Test func aMountIsRiddenWhileItFightsOrFlees() {
        let mount = actor {
            $0.isMount = true
            $0.isInCombat = true
            $0.isFleeing = true
        }
        #expect(mount == nil)
        let paralysed = actor {
            $0.isMount = true
            $0.isParalysed = true
        }
        #expect(paralysed == .refusedUse)
    }

    @Test func furnitureRefusesCombatBeforeAFullPlace() {
        #expect(furniture { _ in } == nil)
        #expect(furniture { $0.isFull = true } == .notice(texts[.usedBySomeoneElse]))
        let inCombat = furniture {
            $0.isFull = true
            $0.playerInCombat = true
        }
        #expect(inCombat == .notice(texts[.combat]))
    }

    /// A bed answers for its places after the checks for resting.
    @Test func aFullBedPassesThePressOn() {
        let bed = furniture {
            $0.isBed = true
            $0.isFull = true
        }
        #expect(bed == nil)
    }

    @Test func aSeatedPlayerAlwaysGetsUp() {
        let seated = furniture {
            $0.playerIsSeated = true
            $0.playerInCombat = true
            $0.isFull = true
        }
        #expect(seated == nil)
    }

    @Test func aPressRefusedByTheOwnUseStillSendsOnActivate() {
        let sending: [ActivationRefusal] = [
            .locked(level: 25, key: nil), .unlocked, .notice(""), .refusedUse, .blocked
        ]
        for refusal in sending {
            #expect(refusal.sendsActivate)
        }
        let silent: [ActivationRefusal] = [.filteredByPerk, .mounted, .beastForm, .inert]
        for refusal in silent {
            #expect(!refusal.sendsActivate)
        }
    }
}
