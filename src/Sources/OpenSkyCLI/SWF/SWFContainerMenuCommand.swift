// `menu container`: drive the container or barter movie through
// `ContainerMenuMovieBridge` with real inventories. A CLI gate because the
// real-data XCTest host is unreliable here (docs/opensky/tools/environment.md).

import Foundation
import OpenSkyCLIArguments
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryInterface
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldState

enum SWFContainerMenuCommand {
    /// How many of the plugin's own item forms seed each side.
    private static let seedPerFamily = 3
    /// Above the quantity slider's limit of five, so `--quantity` has room to move.
    private static let seedCount: Int32 = 8
    private static let playerSeedGold: Int32 = 5000
    private static let merchantSeedGold: Int32 = 800

    static func run(context: CLIContext, arguments: MenuArguments.Container) throws {
        let mode = mode(arguments.mode)
        let side = side(arguments.side)
        let ticks = arguments.drive.ticks
        let downCount = arguments.drive.down
        let transfers = arguments.transfer

        let vfs = context.makeFileSystem()
        let runtime = try SWFMovieRuntime(
            movieScene: SWFMovieLoader(fileSystem: vfs)
                .load(path: ContainerMenuMovieBridge.moviePath(for: mode))
        )
        ContainerMenuMovieBridge.prepare(runtime: runtime)
        runtime.start()
        ContainerMenuMovieBridge.activate(runtime: runtime, mode: mode) { action in
            print("[INFO] menu container action: \(action)")
        }
        for _ in 0 ..< ticks {
            runtime.advance()
        }

        let world = try makeWorld(context: context, mode: mode)
        var model = world.model
        model.select(side: side)
        ContainerMenuMovieBridge.publish(model, runtime: runtime)
        ItemCardSubMenuBridge.showItemsList(runtime: runtime)
        ContainerMenuMovieBridge.publish(model, runtime: runtime)
        publishBar(model, runtime: runtime)
        for _ in 0 ..< ticks {
            runtime.advance()
        }
        printState(runtime, model: model, stage: "published")

        for _ in 0 ..< downCount {
            drive(.down, runtime: runtime, model: &model)
        }
        if downCount > 0 {
            printState(runtime, model: model, stage: "navigated")
        }
        for _ in 0 ..< transfers {
            transfer(world: world, model: &model, runtime: runtime)
        }
        if transfers > 0 {
            printState(runtime, model: model, stage: "traded")
        }
        if let steps = arguments.quantity {
            slide(steps, runtime: runtime, model: model)
        }
        if arguments.confirm {
            print("[INFO] menu container confirm: one item")
            ItemCardSubMenuBridge.showConfirm("Sell for less?", amount: 1, runtime: runtime)
            runtime.advance()
            ItemCardSubMenuBridge.handle(.button(.accept), runtime: runtime)
            runtime.advance()
        }
        printDiagnostics(runtime, mode: mode, model: model)
    }

    /// Opens the item card's slider at the selected stack, steps it, and accepts.
    private static func slide(_ steps: Int, runtime: SWFMovieRuntime, model: ContainerMenuModel) {
        let count = Int(model.selectedEntry?.count ?? 1)
        print("[INFO] menu container quantity: slider at \(count), \(steps) steps")
        ItemCardSubMenuBridge.showQuantity(maximum: count, runtime: runtime)
        runtime.advance()
        let step: MenuInputEvent = steps < 0 ? .move(.left) : .move(.right)
        for _ in 0 ..< abs(steps) {
            ItemCardSubMenuBridge.handle(step, runtime: runtime)
            runtime.advance()
        }
        ItemCardSubMenuBridge.handle(.button(.accept), runtime: runtime)
        runtime.advance()
    }

    private static func mode(_ name: ContainerMenuMode) -> ContainerMenuModel.Mode {
        switch name {
        case .container: .container
        case .barter: .barter
        }
    }

    private static func side(_ name: ContainerMenuSide) -> ContainerMenuModel.Side {
        switch name {
        case .container: .container
        case .player: .player
        }
    }

    // MARK: - World

    /// The engine side of the probe: an in-memory store holding a seeded player
    /// inventory and a seeded container, plus the barter pricing read out of the
    /// install's own GMST records. Nothing is written to the install.
    struct ProbeWorld {
        let items: WorldItemRuntime
        let container: InventoryHolder
        let session: BarterSession
        var model: ContainerMenuModel
    }

    @MainActor
    private static func makeWorld(
        context: CLIContext,
        mode: ContainerMenuModel.Mode
    ) throws -> ProbeWorld {
        let loadOrder = try context.loadOrder()
        let baselines = InventoryBaselineResolver.build(from: loadOrder.plugins)
        let inventory = InventoryRuntime(store: WorldStateStore(), baselines: baselines)
        let items = WorldItemRuntime(inventory: inventory)
        // `.generated` rather than `.container(base:)`: the probe's merchant is
        // an in-memory reference with no CONT record behind it, and a generated
        // owner is exactly the one whose baseline is empty by definition.
        let container = InventoryHolder(
            key: inventory.store.allocateGeneratedKey(),
            owner: .generated,
            cell: nil
        )
        try seed(inventory: inventory, baselines: baselines, container: container)
        let pricing = BarterPricing.resolve(
            store: GameSettingStore(plugins: loadOrder.files)
        )
        print("[INFO] menu container pricing: \(describe(pricing))")
        return ProbeWorld(
            items: items,
            container: container,
            session: BarterSession(runtime: items, merchant: container, pricing: pricing),
            model: ContainerMenuModel.build(
                container: (container, "Probe merchant"),
                mode: mode,
                pricing: pricing,
                runtime: inventory
            )
        )
    }

    /// One stack of each of the first few carryable forms per family on both
    /// sides, plus gold, so both panes and both directions of trade have
    /// something in them.
    @MainActor
    private static func seed(
        inventory: InventoryRuntime,
        baselines: InventoryBaselineResolver,
        container: InventoryHolder
    ) throws {
        for family in ItemDefinition.Family.allCases {
            for definition in baselines.items.definitions(of: family).prefix(seedPerFamily) {
                _ = try? inventory.add(definition.formID, count: seedCount, to: .player)
                _ = try? inventory.add(definition.formID, count: seedCount, to: container)
            }
        }
        try inventory.add(InventoryRuntime.vanillaGoldFormID, count: playerSeedGold, to: .player)
        try inventory.add(
            InventoryRuntime.vanillaGoldFormID, count: merchantSeedGold, to: container
        )
    }

    /// Buys or sells the selected row, whichever side the model is on, and
    /// republishes. Container mode takes or stores instead.
    @MainActor
    private static func transfer(
        world: ProbeWorld,
        model: inout ContainerMenuModel,
        runtime: SWFMovieRuntime
    ) {
        guard let entry = model.selectedEntry else {
            print("[WARNING] menu container: nothing selected to transfer")
            return
        }
        do {
            let outcome = try apply(entry, world: world, model: model)
            print("[INFO] menu container \(outcome)")
        } catch {
            print("[INFO] menu container refused: \(String(describing: error))")
        }
        var rebuilt = ContainerMenuModel.build(
            container: (world.container, model.containerName),
            mode: model.mode,
            pricing: model.pricing,
            runtime: world.items.inventory
        )
        rebuilt.restore(from: model)
        model = rebuilt
        ContainerMenuMovieBridge.publish(model, runtime: runtime)
        publishBar(model, runtime: runtime)
        runtime.advance()
    }

    @MainActor
    private static func apply(
        _ entry: InventoryMenuEntry,
        world: ProbeWorld,
        model: ContainerMenuModel
    ) throws -> String {
        switch (model.mode, model.side) {
        case (.barter, .container):
            let bought = try world.session.buy(entry.item)
            return "bought \(entry.name) for \(bought.gold) gold"
        case (.barter, .player):
            let sold = try world.session.sell(entry.item)
            return "sold \(entry.name) for \(sold.gold) gold"
        case (.container, .container):
            try world.items.inventory.transfer(
                entry.item, count: 1, from: world.container, to: .player
            )
            return "took \(entry.name)"
        case (.container, .player):
            try world.items.inventory.transfer(
                entry.item, count: 1, from: .player, to: world.container
            )
            return "stored \(entry.name)"
        }
    }

    private static func publishBar(_ model: ContainerMenuModel, runtime: SWFMovieRuntime) {
        ItemMenuBar(gold: model.playerGold, carried: model.player.carriedWeight)
            .publish(for: model, runtime: runtime)
    }

    private static func drive(
        _ direction: MenuInputEvent.Direction,
        runtime: SWFMovieRuntime,
        model: inout ContainerMenuModel
    ) {
        let moved = ContainerMenuMovieBridge.navigate(
            direction, model: &model, runtime: runtime
        ) { ContainerMenuMovieBridge.handle($0, runtime: runtime) }
        guard moved else {
            print("[WARNING] menu container: the movie declined \(direction)")
            return
        }
        ContainerMenuMovieBridge.publish(model, runtime: runtime)
        runtime.advance()
    }
}

// MARK: - Reporting

extension SWFContainerMenuCommand {
    private static func describe(_ pricing: BarterPricing) -> String {
        unsafe String(
            format: "speech %.0f, factor %.4f, buy x%.4f, sell x%.4f (%@)",
            pricing.speechSkill,
            pricing.basePriceFactor,
            pricing.basePriceFactor,
            1 / pricing.basePriceFactor,
            pricing.source
        )
    }

    private static func printState(
        _ runtime: SWFMovieRuntime,
        model: ContainerMenuModel,
        stage: String
    ) {
        let categories = ContainerMenuMovieBridge.categoryLabels(runtime: runtime)
        let rows = ContainerMenuMovieBridge.entryLabels(runtime: runtime)
        print(
            "[INFO] menu container \(stage): side \(model.side.rawValue), "
                + "\(categories.count) movie categories, \(rows.count) movie rows, "
                + "engine has \(model.active.categories.count) and \(model.active.entries.count)"
        )
        print("[INFO]   movie rows: \(rows.prefix(12).joined(separator: ", "))")
        let movieIndex = ContainerMenuMovieBridge.selectedIndex(runtime: runtime)
        print(
            "[INFO]   selection: movie \(movieIndex.map(String.init) ?? "none")"
                + ", engine \(model.active.selectedIndex) "
                + "(\(model.selectedEntry?.name ?? "none"))"
        )
        let vendorField = ContainerMenuMovieBridge.vendorGoldText(runtime: runtime) ?? "absent"
        print(
            "[INFO]   gold: player \(model.playerGold), container \(model.containerGold), "
                + "vendor field \(vendorField)"
        )
        if let entry = model.selectedEntry, let price = model.price(for: entry) {
            print("[INFO]   \(model.transferLabel) \(entry.name): \(price) gold")
        }
    }

    private static func printDiagnostics(
        _ runtime: SWFMovieRuntime,
        mode: ContainerMenuModel.Mode,
        model: ContainerMenuModel
    ) {
        let diagnostics = ContainerMenuMovieBridge.diagnostics(runtime: runtime)
        print(
            "[INFO] menu container diagnostics: "
                + "\(ContainerMenuMovieBridge.moviePath(for: mode)), "
                + "\(runtime.nodeCount) nodes, \(diagnostics.faults) faults, "
                + "\(runtime.tally.unimplementedTotal) unimplemented opcodes, "
                + "\(diagnostics.unhandledInvokes) unhandled of "
                + "\(runtime.invokeLog.total) invokes, "
                + "\(diagnostics.missingNames) distinct missing names"
        )
        print(
            "[INFO]   totals: player \(model.player.entries.count) rows, "
                + "container \(model.container.entries.count) rows"
        )
        for entry in runtime.tally.rankedMissing.prefix(20) {
            print("[INFO]   missing \(entry.name) \(entry.count)")
        }
        for entry in runtime.invokeLog.entries where !entry.isHandled {
            print("[INFO]   unhandled \(entry.direction.rawValue) \(entry.name)")
        }
    }
}
