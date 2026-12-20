// What the start-game pass did with each quest
// (docs/skyrim/quests/story-manager.md#start-game-pass).

import Foundation
public import OpenSkyFormatsESM

nonisolated public struct SessionStartReport: Equatable, Sendable {
    public var entries: [SessionStartEntry] = []

    public static let empty = SessionStartReport()

    public init() {}
}

nonisolated public struct SessionStartEntry: Equatable, Sendable {
    public let quest: FormID
    public let editorID: String?
    public let outcome: SessionStartOutcome

    public init(quest: FormID, editorID: String?, outcome: SessionStartOutcome) {
        self.quest = quest
        self.editorID = editorID
        self.outcome = outcome
    }
}

nonisolated public enum SessionStartOutcome: Equatable, Sendable {
    case started
    /// Runtime state exists, from an earlier start or a save, so the pass leaves it.
    case alreadyHasState
    /// The quest store has no key for the quest.
    case notInQuestStore
    case startFailed(String)
}
