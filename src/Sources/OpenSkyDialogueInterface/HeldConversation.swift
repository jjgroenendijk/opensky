// A conversation that waits until its speaker got up from furniture marked Must Exit To
// Talk (docs/skyrim/ai/force-greet-procedure.md#from-a-seat).

public import OpenSkyFormatsESM

nonisolated public struct HeldConversation: Equatable, Sendable {
    /// A player farther away than this at a try ends the wait, units.
    private static let reach: Float = 300

    public let speaker: ReferenceKey
    /// The topic of a force greet; nil when the player started the conversation.
    public let topic: Package.GreetingTopic?

    public init(speaker: ReferenceKey, topic: Package.GreetingTopic?) {
        self.speaker = speaker
        self.topic = topic
    }

    /// Whether the conversation is tried again with the player this far away; nil when the
    /// speaker is dead or not loaded.
    public func lasts(playerDistance: Float?) -> Bool {
        playerDistance.map { $0 <= Self.reach } ?? false
    }
}
