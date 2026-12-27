// Totals, input and readback for the container and barter menu bridge. The
// measured contract is in ContainerMenuMovieBridge.swift.
//
// Everything here degrades: a movie whose shape moved leaves a tally entry and
// an empty readout rather than throwing. List reads and writes go through the
// inventory bridge, so the menus agree on what an `EntriesA` row is.

import Foundation
public import OpenSkyFormatsSWF
import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyRendering

nonisolated extension ContainerMenuMovieBridge {
    /// `BarterMenu.SetBarterMultipliers(afBuyMult, afSellMult)`, which the movie's prices use.
    static func publishMultipliers(_ model: ContainerMenuModel, runtime: SWFMovieRuntime) {
        let factor = model.pricing.basePriceFactor
        runtime.callMovie(
            barterMultiplierCallback,
            atPath: menuPath,
            arguments: [
                .number(factor * model.pricing.buyModifier),
                .number(factor > 0 ? model.pricing.sellModifier / factor : 0)
            ]
        )
    }

    // MARK: - Readback

    /// Faults, distinct unresolved names and unhandled bridge calls, in the
    /// inventory bridge's shape, so the acceptance gates report the same numbers.
    public static func diagnostics(runtime: SWFMovieRuntime) -> InventoryMenuDiagnostics {
        InventoryMenuMovieBridge.diagnostics(runtime: runtime)
    }

    /// The row labels the movie holds, read back out of its own list. These
    /// prove the engine's rows crossed the bridge.
    public static func entryLabels(runtime: SWFMovieRuntime) -> [String] {
        InventoryMenuMovieBridge.entryLabels(runtime: runtime, atPath: itemListPath)
    }

    public static func categoryLabels(runtime: SWFMovieRuntime) -> [String] {
        InventoryMenuMovieBridge.entryLabels(runtime: runtime, atPath: categoryListPath)
    }

    public static func selectedIndex(runtime: SWFMovieRuntime) -> Int? {
        InventoryMenuMovieBridge.selectedIndex(runtime: runtime, atPath: itemListPath)
    }

    /// The merchant purse the movie is showing, read back off the vendor gold
    /// field's own drawn text. Nil when the player info card is not on its
    /// `Barter` frame, which is what a container-mode movie looks like — the
    /// field is placed by that frame and does not exist before it.
    public static func vendorGoldText(runtime: SWFMovieRuntime) -> String? {
        guard let field = runtime.node(atPath: vendorGoldFieldPath, from: runtime.root) else {
            return nil
        }
        return runtime.text(of: field)
    }

    // MARK: - Outbound calls

    /// Maps one outbound call onto an engine action.
    ///
    /// The row index is the first numeric argument, as it is for
    /// `inventorymenu.swf`. A call carrying none acts on the selected row, which
    /// index 0 stands for only because the caller re-selects before acting.
    public static func action(named name: String, arguments: [AS2Value]) -> ContainerMenuAction {
        let amount = arguments.lazy.compactMap { value -> Int? in
            guard case let .number(number) = value, number.isFinite, number >= 1 else {
                return nil
            }
            return Int(number)
        }.first ?? 1
        switch name {
        case "ItemTransfer", "ItemSelect": return .transfer(count: amount)
        case "TakeAllItems": return .takeAll
        case "EquipItem": return .equipSelected
        case "QuantitySliderOpen":
            return .subMenu(open: arguments.first == .boolean(true))
        case "UpdateItem3D": return .item3D(visible: arguments.first == .boolean(true))
        case "StartMouseRotation": return .itemHeld(true)
        case "StopMouseRotation": return .itemHeld(false)
        case "ZoomItemModel":
            return .zoomStep(InventoryMenuMovieBridge.wheelStep(arguments))
        default: return .close
        }
    }

    // MARK: - Input

    /// Routes an engine menu event into the Flash key model so the movie's own
    /// CLIK focus path moves the selection.
    @discardableResult
    public static func handle(_ event: MenuInputEvent, runtime: SWFMovieRuntime) -> Bool {
        guard let key = InventoryMenuMovieBridge.key(for: event) else {
            return false
        }
        let down = runtime.handle(.keyDown(code: key.code, ascii: key.ascii))
        let up = runtime.handle(.keyUp(code: key.code))
        return down || up
    }

    /// Delivers one menu event through the renderer, which resynchronizes the
    /// drawn command stream with whatever the movie changed. Any other route
    /// repaints late.
    @MainActor
    @discardableResult
    public static func send(_ event: MenuInputEvent, renderer: any RendererPort) throws -> Bool {
        try InventoryMenuMovieBridge.send(event, renderer: renderer)
    }
}
