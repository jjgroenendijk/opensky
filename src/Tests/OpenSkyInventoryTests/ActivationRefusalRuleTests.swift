// The use-key presses an actor or a piece of furniture refuses, with a notice or silently
// (docs/skyrim/world/interaction.md#refused-activations).

import OpenSkyFormatsESM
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
        #expect(actor { $0.isInCombat = true } == .nothing)
        #expect(actor { $0.isBleedingOut = true } == .nothing)
        #expect(actor { $0.isChangingSeat = true } == .nothing)
        #expect(actor { $0.isReanimated = true } == .refusedUse)
        #expect(actor { $0.isCommanded = true } == .refusedUse)
        #expect(actor { $0.isFading = true } == .refusedUse)
        #expect(actor { $0.lineEndRuns = true } == .refusedUse)
    }

    /// The End script of a line comes before the scene, and a commander before the fight, so
    /// a summon that fights is refused and not silent. A mount passes the commander test.
    @Test func theRefusalsComeInTheOrderOfTheGame() {
        let lineEnd = actor {
            $0.lineEndRuns = true
            $0.sceneBlocks = true
        }
        #expect(lineEnd == .refusedUse)
        let inScene = actor {
            $0.sceneBlocks = true
            $0.isCommanded = true
        }
        #expect(inScene == .notice("This person is busy."))
        let summon = actor {
            $0.isCommanded = true
            $0.isInCombat = true
        }
        #expect(summon == .refusedUse)
        let mount = actor {
            $0.isCommanded = true
            $0.isMount = true
        }
        #expect(mount == nil)
    }

    @Test func anActorThatFleesFromThePlayersGroupDoesNothing() {
        let foe = actor {
            $0.isFleeing = true
            $0.fightsPlayersGroup = true
        }
        #expect(foe == .nothing)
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
            .locked(level: 25, key: nil), .unlocked, .notice(""), .refusedUse, .nothing,
            .blocked
        ]
        for refusal in sending {
            #expect(refusal.sendsActivate)
        }
        let silent: [ActivationRefusal] = [
            .filteredByPerk, .mounted, .beastForm, .inert, .stuckProjectile
        ]
        for refusal in silent {
            #expect(!refusal.sendsActivate)
        }
    }

    private static func target(
        _ action: InteractionAction, seats: [FurnitureSeat] = []
    ) -> PlacedInteraction {
        var interaction = PlacedInteraction(
            reference: FormID(0x10), base: FormID(0x20), position: .zero, name: "Target",
            action: action, actionLabel: "Use", sounds: nil
        )
        interaction.seats = seats
        return interaction
    }

    @Test func aRefusalSoundsAndAUseWithoutEffectIsSilent() {
        let door = Self.target(.open)
        for refusal: ActivationRefusal in [
            .locked(level: 25, key: nil), .refusedUse, .blocked, .inert
        ] {
            #expect(ActivationRefusalRule.playsFailedSound(refusal, on: door))
        }
        for refusal: ActivationRefusal in [
            .unlocked, .filteredByPerk, .mounted, .beastForm, .nothing, .stuckProjectile
        ] {
            #expect(!ActivationRefusalRule.playsFailedSound(refusal, on: door))
        }
    }

    @Test func aNoticeSoundsForAnActorAndNotForFurniture() {
        let notice = ActivationRefusal.notice("This person is busy.")
        #expect(ActivationRefusalRule.playsFailedSound(notice, on: Self.target(.talk)))
        let seat = FurnitureSeat(
            position: .zero, heading: 0, animationType: 1, keyword: nil
        )
        let chair = Self.target(.activate, seats: [seat])
        #expect(!ActivationRefusalRule.playsFailedSound(notice, on: chair))
        #expect(ActivationRefusalRule.playsFailedSound(.blocked, on: chair))
    }

    @Test func anActivatorIsAlwaysSilent() {
        #expect(!ActivationRefusalRule.playsFailedSound(.blocked, on: Self.target(.activate)))
    }
}
