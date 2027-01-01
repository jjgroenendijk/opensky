nonisolated public struct MessageBoxPresentation: Equatable, Sendable {
    public let request: MessageBoxRequest
    /// The button with the focus, nil while only a click or a letter key can answer.
    public let selection: Int?

    public init(request: MessageBoxRequest, selection: Int?) {
        self.request = request
        self.selection = selection
    }

    public static let hint = "W/S: choose   E or Enter: accept"
}
