// The crosshair verb from the game's verb settings: theft, books, beds, seats, open
// doors, owned beds, and a sneaking player at an actor.

@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyWorldInterface
import simd
import Testing

struct ActivationPromptTests {
    private func interaction(_ action: InteractionAction) -> PlacedInteraction {
        PlacedInteraction(
            reference: FormID(0x10), base: FormID(0x20), position: .zero,
            name: "Thing", action: action, actionLabel: action.defaultLabel, sounds: nil
        )
    }

    @Test func aTheftShowsTheStealVerbs() {
        let theft = ActivationPromptContext(isTheft: true)
        #expect(ActivationPrompt.text(for: interaction(.take), context: theft) == .steal)
        #expect(ActivationPrompt.text(for: interaction(.search), context: theft) == .stealFrom)
        #expect(ActivationPrompt.text(for: interaction(.search), context: .init()) == .search)
    }

    @Test func anAutomaticDoorReadsTo() {
        var door = interaction(.open)
        #expect(ActivationPrompt.text(for: door, context: .init()) == .open)
        door.isAutomaticDoor = true
        #expect(ActivationPrompt.text(for: door, context: .init()) == .to)
    }

    @Test func aBookReadsAndASneakingPlayerPickpockets() {
        #expect(
            ActivationPrompt.text(for: interaction(.take), context: .init(isBook: true)) == .read
        )
        let sneaking = ActivationPromptContext(isPlayerSneaking: true)
        var pockets = interaction(.talk)
        pockets.talkOpensPockets = true
        #expect(ActivationPrompt.text(for: pockets, context: sneaking) == .pickpocket)
        #expect(ActivationPrompt.text(for: pockets, context: .init()) == .talk)
        // A teammate, or a race without the pickpocket flag, still reads Talk.
        #expect(ActivationPrompt.text(for: interaction(.talk), context: sneaking) == .talk)
    }

    /// Reading a book is no theft; a spell tome is taken or stolen.
    @Test func aBookReadsAlsoWhenItIsOwned() {
        var context = ActivationPromptContext(isBook: true, isTheft: true)
        #expect(ActivationPrompt.text(for: interaction(.take), context: context) == .read)
        context.isSpellTome = true
        #expect(ActivationPrompt.text(for: interaction(.take), context: context) == .steal)
        context.isTheft = false
        #expect(ActivationPrompt.text(for: interaction(.take), context: context) == .take)
    }

    @Test func aStackShowsItsCountButABookDoesNot() {
        var context = ActivationPromptContext()
        context.stackCount = 5
        func name(_ context: ActivationPromptContext) -> String {
            ActivationPrompt.labelled(interaction(.take), context: context, texts: .vanilla).name
        }
        #expect(name(context) == "Thing (5)")
        context.isTheft = true
        #expect(name(context) == "Thing (5)")
        context.isBook = true
        #expect(name(context) == "Thing")
        #expect(name(ActivationPromptContext()) == "Thing")
    }

    @Test func aPlantStealsHarvestsOrKeepsItsOwnVerb() {
        let theft = ActivationPromptContext(isTheft: true)
        var plant = interaction(.harvest)
        #expect(ActivationPrompt.text(for: plant, context: .init()) == .activate)
        plant.isTree = true
        #expect(ActivationPrompt.text(for: plant, context: .init()) == .harvest)
        plant.hasLabelOverride = true
        #expect(ActivationPrompt.text(for: plant, context: .init()) == nil)
        #expect(ActivationPrompt.text(for: plant, context: theft) == .steal)
    }

    @Test func aCorpseIsSearchedAndNeverStolenFrom() {
        var corpse = interaction(.search)
        corpse.isCorpse = true
        let theft = ActivationPromptContext(isTheft: true)
        #expect(ActivationPrompt.text(for: corpse, context: theft) == .search)
    }

    @Test func furnitureSitsOrSleepsAndAnAuthoredVerbStays() {
        var bed = interaction(.use)
        bed.seats = [
            FurnitureSeat(position: .zero, heading: 0, animationType: 2, keyword: nil)
        ]
        #expect(ActivationPrompt.text(for: bed, context: .init()) == .sleep)
        var chair = interaction(.use)
        chair.seats = [
            FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        ]
        #expect(ActivationPrompt.text(for: chair, context: .init()) == .sit)
        #expect(ActivationPrompt.text(for: interaction(.use), context: .init()) == .use)
        var authored = interaction(.activate)
        authored.hasLabelOverride = true
        #expect(ActivationPrompt.text(for: authored, context: .init()) == nil)
        let relabelled = ActivationPrompt.labelled(
            interaction(.take), context: .init(), texts: .vanilla
        )
        #expect(relabelled.actionLabel == "Take")
    }

    @Test func anOpenDoorClosesAndAnOwnedBedSaysSo() {
        let open = ActivationPromptContext(isOpen: true)
        #expect(ActivationPrompt.text(for: interaction(.open), context: open) == .close)
        #expect(ActivationPrompt.text(for: interaction(.open), context: .init()) == .open)
        var bed = interaction(.use)
        bed.seats = [
            FurnitureSeat(position: .zero, heading: 0, animationType: 2, keyword: nil)
        ]
        let owned = ActivationPrompt.labelled(bed, context: .init(isTheft: true), texts: .vanilla)
        #expect(owned.actionLabel == "Sleep")
        #expect(owned.name == "Thing (Owned)")
    }

    @Test func aShowOwnerContainerNamesItsOwner() {
        let context = ActivationPromptContext(isTheft: true, ownerName: "Brenuin")
        let urn = ActivationPrompt.labelled(interaction(.search), context: context, texts: .vanilla)
        #expect(urn.name == "Brenuin's Thing")
        let plain = ActivationPrompt.labelled(
            interaction(.search),
            context: .init(),
            texts: .vanilla
        )
        #expect(plain.name == "Thing")
    }

    /// A quest alias's display name replaces the target's own name.
    @Test func aDisplayNameReplacesTheName() {
        let context = ActivationPromptContext(displayName: "Krev's Iron Sword")
        let sword = ActivationPrompt.labelled(interaction(.take), context: context, texts: .vanilla)
        #expect(sword.name == "Krev's Iron Sword")
    }
}
