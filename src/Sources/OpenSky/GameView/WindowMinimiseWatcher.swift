// Reports when a window is minimised and restored. A minimised window shows nothing,
// but the game view's timer keeps calling `draw`, so the renderer must be told.

import AppKit

@MainActor
final class WindowMinimiseWatcher {
    private var observers: [any NSObjectProtocol] = []

    /// Calls `drawsChanged` with false when `window` is minimised and true when it is
    /// restored. A new call replaces the window watched before.
    func watch(_ window: NSWindow?, drawsChanged: @escaping @MainActor (Bool) -> Void) {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return }
        let changes: [(Notification.Name, Bool)] = [
            (NSWindow.didMiniaturizeNotification, false),
            (NSWindow.didDeminiaturizeNotification, true)
        ]
        observers = changes.map { name, draws in
            NotificationCenter.default
                .addObserver(forName: name, object: window, queue: .main) { _ in
                    MainActor.assumeIsolated { drawsChanged(draws) }
                }
        }
    }
}
