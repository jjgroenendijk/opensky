// Which events of a synchronized clip reach its own actor's graph.
// See docs/skyrim/animation/paired-animations.md#whose-event-is-it.

/// The event filter of a `BSSynchronizedClipGenerator`.
nonisolated public enum SynchronizedClipEvents {
    /// The prefix of a half whose generator stores none: the lead's half.
    public static let defaultPrefix = "NPC"
    /// Every prefix a vanilla generator uses: `2_` is the only one stored.
    public static let prefixes = ["2_", defaultPrefix]
    /// Ends the pair for both actors, so it passes as it is.
    public static let pairEnd = "PairEnd"

    /// The event the graph hears for `name` sent by a clip under a generator with
    /// `prefix`, or nil when the generator drops it. `declares` says whether the graph
    /// declares an event by exactly this name. Every match is case-sensitive, and the
    /// prefix comes off once.
    public static func ownEvent(
        _ name: String, prefix: String, declares: (String) -> Bool
    ) -> String? {
        if name == pairEnd {
            return declares(name) ? name : nil
        }
        let prefix = prefix.isEmpty ? defaultPrefix : prefix
        guard name.count > prefix.count, name.hasPrefix(prefix) else { return nil }
        let own = String(name.dropFirst(prefix.count))
        return declares(own) ? own : nil
    }
}
