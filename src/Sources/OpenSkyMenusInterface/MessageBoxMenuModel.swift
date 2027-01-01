import Foundation

nonisolated public struct MessageBoxRequest: Equatable, Sendable {
    public var text: String
    /// Never empty: the init adds an OK button.
    public let buttons: [MessageBoxButton]
    /// The suspended `Message.Show` call, or nil for `Debug.MessageBox`.
    public let token: UInt64?

    public init(text: String, buttons: [MessageBoxButton], token: UInt64?) {
        self.text = text
        self.buttons = buttons.isEmpty
            ? [MessageBoxButton(index: 0, text: MessageBoxButton.defaultText)]
            : buttons
        self.token = token
    }

    /// What the movie gets: one label per `MESG` button, with a space for a hidden one.
    public var labels: [String] {
        (0 ... (buttons.last?.index ?? 0)).map { index in
            buttons.first { $0.index == index }?.text ?? " "
        }
    }
}
