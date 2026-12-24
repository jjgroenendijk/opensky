// When each speaker, and every speaker together, may next say each kind of line
// (docs/skyrim/dialogue/speech-timers.md).

import Foundation
public import OpenSkyDialogueInterface
public import OpenSkyFormatsESM

/// When each speaker may next say each kind of line, in seconds of the caller's clock.
/// A shared slot holds a line back for every speaker, such as the gap after a hello.
nonisolated public struct NPCSpeechClock: Equatable, Sendable {
    private enum Slot: Hashable, Sendable {
        case own(ReferenceKey, NPCSpeechLine)
        case shared(NPCSpeechLine)
        /// The one wait of the comments on every act of the player.
        case playerComment
    }

    private static let actSeconds = 0.1

    private var readyAt: [Slot: Double] = [:]

    public init() {}

    public func isReady(_ line: NPCSpeechLine, speaker: ReferenceKey, now: Double) -> Bool {
        isSharedReady(line, now: now)
            && now >= readyAt[.own(speaker, line)] ?? -.infinity
    }

    /// Whether the shared slot of `line` has passed, whoever speaks.
    public func isSharedReady(_ line: NPCSpeechLine, now: Double) -> Bool {
        now >= readyAt[Self.sharedSlot(of: line)] ?? -.infinity
    }

    private static func sharedSlot(of line: NPCSpeechLine) -> Slot {
        switch line {
        case .playerAction, .knockOver: .playerComment
        default: .shared(line)
        }
    }

    public mutating func note(
        _ line: NPCSpeechLine, speaker: ReferenceKey, now: Double, wait: Double,
        sharedWait: Double? = nil
    ) {
        readyAt[.own(speaker, line)] = now + max(0, wait)
        if let sharedWait {
            readyAt[Self.sharedSlot(of: line)] = now + max(0, sharedWait)
        }
    }

    /// The player did something: with less than 0.1 seconds left, the wait becomes 0.1.
    public mutating func noteAct(now: Double) {
        readyAt[.playerComment] = max(
            readyAt[.playerComment] ?? -.infinity, now + Self.actSeconds
        )
    }

    /// The next act of the player gets a comment without a wait.
    public mutating func endCommentWait() {
        readyAt[.playerComment] = nil
    }
}
