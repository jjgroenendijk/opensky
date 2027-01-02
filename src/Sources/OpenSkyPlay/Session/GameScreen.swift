// What a running game needs from the Mac window or the phone screen it is shown in. The
// session knows nothing else about the app around it.

public import CoreGraphics
public import OpenSkyAgentAdapters
public import OpenSkyMenus

public protocol GameScreen: AnyObject {
    /// The view's size in points, the space of a `MenuPointerEvent`.
    var viewBounds: CGRect { get }
    var drawableSize: CGSize { get }
    /// The readout and frame loop of a benchmark tour; nil where a tour shows nothing.
    var benchmarkView: (any BenchmarkViewPort)? { get }

    /// Gives the keyboard back to the game.
    func focusGame()
    /// A menu that is used with a cursor opened, or the last one closed.
    func setMenuCursorFree(_ free: Bool)
    /// Puts the cursor at a place from the middle of the view, -1 to 1 with y up.
    func placeCursor(_ place: SIMD2<Float>)
    func applyBindings(_ bindings: InputBindings)
    /// The player chose to quit: the Mac app ends, and the phone shows its start screen.
    func quitGame()
}

/// The screen of a session that is built without a window, as in a test.
final class NoGameScreen: GameScreen {
    let viewBounds = CGRect.zero
    let drawableSize = CGSize.zero
    let benchmarkView: (any BenchmarkViewPort)? = nil

    func focusGame() {}
    func setMenuCursorFree(_: Bool) {}
    func placeCursor(_: SIMD2<Float>) {}
    func applyBindings(_: InputBindings) {}
    func quitGame() {}
}
