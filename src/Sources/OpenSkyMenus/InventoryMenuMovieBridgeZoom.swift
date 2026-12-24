// The item zoom's calls into the inventory movie: its fade, and the mouse wheel, which the
// movie turns into a zoom step or a scrolled list. See docs/skyrim/ui/item-preview.md#zoom.

public import OpenSkyFormatsSWF

nonisolated extension InventoryMenuMovieBridge {
    /// Fades the menu out for a zoom in, or back in. The movie turns its lists off and on.
    public static func toggleFade(runtime: SWFMovieRuntime) {
        runtime.callMovie("ToggleMenuFade")
    }

    /// Whether the menu takes keys: false from a fade out to the end of the fade in. A movie
    /// without the flag takes them.
    public static func isFadedIn(runtime: SWFMovieRuntime) -> Bool {
        runtime.node(atPath: menuPath, from: runtime.root)?.object
            .lookup("bFadedIn")?.property.value != .boolean(false)
    }

    /// Whole steps of the wheel, up positive. The movie sees one call for each step.
    @discardableResult
    public static func turnWheel(steps: Int, runtime: SWFMovieRuntime) -> Bool {
        var isUsed = false
        for _ in 0 ..< abs(steps) {
            isUsed = runtime.handle(.pointerWheel(delta: steps > 0 ? 1 : -1)) || isUsed
        }
        return isUsed
    }
}
