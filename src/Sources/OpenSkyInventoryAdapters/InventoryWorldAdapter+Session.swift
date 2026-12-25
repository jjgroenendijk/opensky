// `InventoryWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

extension InventoryWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some InventoryWorldHosts,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        interactions.registerInventoryWorldItems(stage: stage)
    }
}

/// What the use key does on a placed item, bed, chair, or book, before the inventory rules.
final class InventoryInteractions {
    let hosts: any InventoryWorldHosts

    init(hosts: any InventoryWorldHosts) {
        self.hosts = hosts
    }

    var game: any InventoryWorldHost {
        hosts
    }

    var crosshairInteraction: PlacedInteraction? {
        game.hud.interactionTarget?.interaction
    }

    func isBook(_ base: FormID) -> Bool {
        game.menuScreens.book.isBook(base)
    }

    /// The owner's name for the prompt (docs/skyrim/formats/item-records.md). A faction
    /// without a name gives an empty one.
    func shownOwner(of interaction: PlacedInteraction) -> String? {
        let factions = hosts.worldRecords?.factionStore
        switch hosts.inventory.runtime?.shownOwner(of: interaction) {
        case let .faction(key, _)?:
            let name = factions?.faction(key: key)?.faction.name
            return name.flatMap { hosts.mapWorld.text($0, kind: .strings) } ?? ""
        case let .actor(key)?:
            guard
                let base = factions?
                    .localFormID(of: key, inPlugin: FormIDResolver.loadOrderSpaceName)
            else { return nil }
            if base == InventoryBaselineResolver.playerBase {
                let identity = hosts.worldState
                    .component(PlayerIdentityState.self, for: .player)
                if let identity {
                    return identity.name
                }
            }
            return hosts.actorWorld.displayName(of: key, base: base)
        case nil:
            return nil
        }
    }

    /// A quest alias's name, else for a stuck projectile its `PROJ` `FULL`: it is drawn as
    /// its ammunition, but never named after it (docs/skyrim/combat/projectiles.md).
    func questDisplayName(of interaction: PlacedInteraction) -> String? {
        guard
            let key = SpawnedReferenceIdentity.key(for: interaction.reference)
            ?? game.streamer.referenceEntry(formID: interaction.reference)?.key
        else { return nil }
        if let name = hosts.actorWorld.questDisplayName(of: key, baseName: interaction.name) {
            return name
        }
        guard let stuck = hosts.combat.stuckProjectileActivation(key) else { return nil }
        return stuck.name.flatMap { game.mapWorld.text($0, kind: .strings) } ?? ""
    }

    func registerInventoryWorldItems(stage: SessionStage) {
        WorldItems.registerInventoryWorldItems(self, on: stage.streamer.events.onInteraction)
    }

    /// The use key on one target: a book, a bed, a seat, or a corpse first, then the
    /// item actions, then the menu the action opens.
    func use(_ interaction: PlacedInteraction) {
        let action = interaction.action
        if action == .take, openBook(interaction) {
            return
        }
        if leaveSeat(interaction) {
            return
        }
        if useBed(interaction) || useFurniture(interaction) || searchCorpse(interaction) {
            return
        }
        InventoryCommandRunner(game: hosts)
            .run(game.inventory.itemActions.handleInteraction(action))
        if action == .search {
            game.containerMenu.open()
        }
        if action == .use, game.inventory.isCrafting {
            game.menuScreens.crafting.open()
        }
    }

    /// Any furniture makes a player who already sits get up.
    func leaveSeat(_ interaction: PlacedInteraction) -> Bool {
        let isFurniture = !interaction.seats.isEmpty || interaction.station != nil
            || interaction.isBed
        guard isFurniture, game.furniture.occupancies[.player] != nil else { return false }
        game.furniture.stand(.player)
        return true
    }

    /// A bed opens the rest menu; an inmate's bed asks to serve the sentence (UESP
    /// "Skyrim:Crime").
    func useBed(_ interaction: PlacedInteraction) -> Bool {
        guard interaction.isBed else { return false }
        if game.crime.jailStay != nil {
            askToServeSentence()
        } else {
            game.menuScreens.sleepWait.open(sleeping: true, bed: interaction.reference)
        }
        return true
    }

    func askToServeSentence() {
        let words = game.mapWorld.settingTexts(MessageBoxText.self)
        game.messages.presentChoices(
            title: nil, text: game.crime.crimeTexts.serveSentenceQuestion,
            buttons: [words[.yes], words[.no]]
        ) { [weak self] answer in
            guard answer == 0, let self else { return }
            game.crime.serveSentence()
        }
    }

    /// A chair or a bench seats the player. A crafting station keeps its menu, and a bed
    /// its rest menu. False while the furniture switch is off.
    func useFurniture(_ interaction: PlacedInteraction) -> Bool {
        guard
            !interaction.seats.isEmpty,
            (interaction.station?.workbench.benchType ?? WorkbenchType.none) == WorkbenchType.none,
            let key = game.streamer.referenceEntry(formID: interaction.reference)?.key
        else { return false }
        if case .failure(.disabled) = game.furniture.use(key, by: .player) {
            return false
        }
        return true
    }

    /// Searching a dead actor opens the container menu on its inventory.
    /// - Returns: false when `interaction` is no dead actor.
    func searchCorpse(_ interaction: PlacedInteraction) -> Bool {
        guard interaction.action == .search, interaction.isCorpse else { return false }
        if
            let key = game.streamer.referenceEntry(formID: interaction.reference)?.key,
            game.ragdoll.searchCorpse(key)
        {
            game.containerMenu.open()
        }
        return true
    }

    /// The turn and scale the book lies with now.
    func glideStart(of reference: FormID) -> BookGlideStart {
        guard let entry = game.streamer.referenceEntry(formID: reference) else {
            return .unplaced
        }
        let placed = hosts.worldState.resolvedState(for: entry).transform
        return .placed(rotation: placed.rotation, scale: placed.scale)
    }

    /// A book is read where it lies, as in the game; its bar offers to take it. A spell tome
    /// is picked up instead, and does nothing when it cannot be taken.
    func openBook(_ interaction: PlacedInteraction) -> Bool {
        let book = game.menuScreens.book
        guard book.isBook(interaction.base), let runtime = game.inventory.runtime else {
            return false
        }
        if let items = game.inventory.itemDefinitions, items.teachesSpell(interaction.base) != nil {
            return items.books[interaction.base.rawValue]?.flags.contains(.cannotBeTaken) == true
        }
        let offer = BookTakeOffer(
            isTheft: runtime.isTheft(interaction), reference: interaction.reference
        ) { [game] in
            game.inventory.itemActions.take(interaction)
        }
        return book.open(
            item: interaction.base, takeOffer: offer, copy: nil,
            start: glideStart(of: interaction.reference)
        )
    }
}

extension InventoryInteractions {
    /// Handles the interactions with items in the world.
    enum WorldItems {}
}

extension InventoryInteractions.WorldItems {
    static func registerInventoryWorldItems(
        _ owner: InventoryInteractions,
        on interactions: FrameSchedule<InteractionStep, InteractionEvent>
    ) {
        interactions.register(.worldItems) { [weak owner] event in
            owner?.use(event.target.interaction)
        }
    }
}
