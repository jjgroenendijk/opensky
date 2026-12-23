// The last line of each actor, in or out of the conversation menu: whom it was for, and the
// `TRDT` emotion of each response.
// See docs/skyrim/scripting/condition-functions-world.md#dialogue-lines.

public import OpenSkyFormatsESM

/// What the dialogue line functions read of one actor.
nonisolated public struct ActorSpeechFacts: Equatable, Sendable {
    public var isTalking = false
    /// It talks outside the menu, and its dialogue target is the player.
    public var greetsPlayer = false
    /// The emotion number, or -1 for a response without the "use emotion animation" flag.
    public var emotion = 0
    public var emotionValue = 0

    public init() {}
}

nonisolated public struct ActorSpeechMemory: Equatable, Sendable {
    private struct Line: Equatable {
        var responses: [ActorSpeechFacts]
        var greetsPlayer: Bool
    }

    private var lines: [ReferenceKey: Line] = [:]

    public init() {}

    public var speakers: Set<ReferenceKey> {
        Set(lines.keys)
    }

    public mutating func note(
        _ responses: [TopicInfo.Response], by speaker: ReferenceKey, greetsPlayer: Bool
    ) {
        lines[speaker] = Line(responses: responses.map { response in
            var facts = ActorSpeechFacts()
            facts.emotion = response.usesEmotionAnimation ? Int(response.emotion.rawValue) : -1
            facts.emotionValue = Int(response.emotionValue)
            return facts
        }, greetsPlayer: greetsPlayer)
    }

    /// The end of a conversation makes its speaker neutral.
    public mutating func conversationEnded(with speaker: ReferenceKey) {
        lines[speaker] = nil
    }

    /// `response` is the one the actor says now, from 0. A line that is over keeps the
    /// emotion of its last response.
    public func facts(
        of speaker: ReferenceKey, saying response: Int?, isTalking: Bool
    ) -> ActorSpeechFacts {
        guard let line = lines[speaker] else { return ActorSpeechFacts() }
        let current = response.flatMap { line.responses.indices.contains($0) ? $0 : nil }
        var facts = current.map { line.responses[$0] } ?? line.responses.last
            ?? ActorSpeechFacts()
        facts.isTalking = isTalking
        facts.greetsPlayer = isTalking && line.greetsPlayer
        return facts
    }
}
