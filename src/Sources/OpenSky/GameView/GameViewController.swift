// Hosts the MTKView of one game on the Mac: the window's input goes into the `GameRun`,
// and a game that cannot start shows its reason.

import AppKit
import MetalKit
import OpenSkyPlay
import OpenSkyRendering

final class GameViewController: NSViewController, GameWindowContent {
    /// Set before the view loads.
    var run = GameRun()

    var onSessionStart: ((GameRun) -> Void)? {
        get { run.onSessionStart }
        set { run.onSessionStart = newValue }
    }

    override func loadView() {
        let gameView = GameMetalView(frame: NSRect(x: 0, y: 0, width: 1280, height: 720))
        wireInput(gameView)
        view = gameView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard let gameView = view as? GameMetalView else { return }
        do {
            try run.start(in: gameView, screen: gameView)
        } catch {
            show(message: error.message)
        }
    }

    private func wireInput(_ gameView: GameMetalView) {
        let run = run
        gameView.input = run.cameraInput
        gameView.menuMode = run.menuMode
        gameView.dispatcherSource = { [weak run] in run?.dispatcher }
        gameView.onInputEvent = { [weak run] in run?.noteInputEvent($0) }
        gameView.onCapturedKey = { [weak run] in run?.captureKey(scanCode: $0) ?? false }
        gameView.onScroll = { [weak run] in run?.scroll(steps: $0) }
        gameView.onMapTurnHeld = { [weak run] in run?.holdMapTurn($0) }
        gameView.onEraseHeld = { [weak run] in run?.holdErase($0) }
        gameView.onTypedText = { [weak run] in run?.type($0) ?? false }
        gameView.onMenuLetter = { [weak run] in run?.press(letter: $0) }
        gameView.onConsoleKey = {
            guard ConsoleWindowController.isEnabled else { return false }
            NotificationCenter.default.post(
                name: ConsoleWindowController.toggleRequested,
                object: nil
            )
            return true
        }
    }

    private func show(message: String) {
        let label = NSTextField(wrappingLabelWithString: message)
        label.alignment = .center
        label.font = Theme.displayFont(size: 16)
        label.textColor = Theme.parchment
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32)
        ])
    }

    func writeScreenshot(to url: URL) async throws {
        try await WindowCapture.write(from: run.renderer, to: url)
    }
}
