// The magic menu: the player's known spells and powers by kind. Accept readies the selected
// spell in the default hand, and each attack button in its own.
// See docs/skyrim/ui/magic-menu.md#magic-menu.

import Foundation
import OpenSkyFormatsSWF
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
public import OpenSkyMenusInterface
import OpenSkyRendering

/// What the magic menu needs from the app.
public protocol MagicMenuWorld: ItemPreviewWorld {
    /// The known spells, grouped by the tabs the menu shows.
    var magicMenuCategories: [ItemListCategory] { get }
    /// The player's numbers for the bar under the list.
    var itemMenuBar: ItemMenuBar { get }
    /// Readies the known spell at `index` or takes it off; the outcome text.
    func readySpell(at index: Int, _ press: HandPress) -> String
    /// What the unlock key does on the row at `index`; nil for a row that is no shout.
    func shoutUnlockStep(at index: Int) -> ShoutUnlockStep?
    func unlockShout(at index: Int) -> ShoutUnlockReply
    func confirm(_ text: String, answer: @escaping (Bool) -> Void)
}

public final class MagicMenuCoordinator: ItemListMenuScreen {
    public static let identifier: MenuIdentifier = "MagicMenu"
    public static let hint = "W/S: spell   A/D: tab   E: ready   R: left hand   Esc: close"
    private weak var world: (any MagicMenuWorld)?

    public init(
        menuMode: MenuModeController,
        movies: (any MenuMovieLoading)? = nil,
        hud: (any MenuLayerOwner)? = nil,
        world: (any MagicMenuWorld)? = nil,
        itemPreview: ItemPreviewControls? = nil
    ) {
        self.world = world
        super.init(
            identifier: Self.identifier,
            movie: ItemListScreenMovie(
                path: ItemListMenuMovieBridge.magicMoviePath, title: "Magic", hint: Self.hint
            ),
            menuMode: menuMode, layer: (movies, hud), world: world,
            itemPreview: itemPreview
        )
    }

    @discardableResult
    public func open() -> Bool {
        guard !isOpen, world != nil else { return false }
        lastResult = "Open"
        presentList()
        return true
    }

    override func loadCategories() -> [ItemListCategory] {
        world?.magicMenuCategories ?? []
    }

    override func publishMovie(_ runtime: SWFMovieRuntime) {
        super.publishMovie(runtime)
        world?.itemMenuBar.publish(runtime: runtime)
    }

    /// The menu display object of the selected spell or shout.
    override func previewModel() -> ItemPreviewModel? {
        model.selected?.displayObject
            .flatMap { world?.modelPath(ofDisplayObject: $0) }
            .map { ItemPreviewModel(path: $0) }
    }

    /// The left-hand key on a shout unlocks its next word instead.
    override func choose(_ row: ItemListRow, _ press: HandPress) -> String {
        guard let world else { return "No game" }
        let index = Int(row.tag)
        guard press == .leftAttack, let step = world.shoutUnlockStep(at: index) else {
            return world.readySpell(at: index, press)
        }
        switch step {
        case let .refuse(text):
            world.showHUDNotification(text)
            return text
        case let .ask(text):
            world.confirm(text) { [weak self] yes in
                guard yes, let self, let world = self.world else { return }
                let reply = world.unlockShout(at: index)
                lastResult = reply.text
                if let sound = reply.sound {
                    world.renderer?.swfSoundPlayer?(sound)
                }
                reload()
                playLearnedWord()
            }
            return text
        }
    }

    /// The card again with `soulSpent`, so the movie plays the new word's `Learn` animation.
    private func playLearnedWord() {
        guard let row = model.selected, let card = row.spellCard else { return }
        movie.publish { runtime in
            InventoryMenuMovieBridge.publishSpellCard(
                card, name: row.name, soulSpent: true, runtime: runtime
            )
        }
    }
}
