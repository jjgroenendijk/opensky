// The step before a menu's long text reaches its movie. See docs/skyrim/ui/messages.md#line-ends.

nonisolated enum MenuBodyText {
    /// Each carriage return becomes a space, so a CR LF pair gives one line break.
    static func withoutCarriageReturns(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.map { $0 == "\r" ? " " : $0 })
        return String(scalars)
    }
}
