// The display name a quest alias gives a reference: a MESG, the quest, and the quest's
// run. The text is built when the name is shown (docs/skyrim/ui/journal.md#display-names).

public import OpenSkyFormatsESM
public import OpenSkyWorldState

nonisolated public struct QuestDisplayName: WorldStateComponent, Hashable, Sendable {
    /// The `MESG` whose `FULL` the text starts from. Nil starts from the base object's `FULL`.
    public var message: FormID?
    public var quest: FormID
    public var run: UInt32

    public static var componentKind: WorldStateComponentKind {
        .questDisplayName
    }

    public init(message: FormID?, quest: FormID, run: UInt32) {
        self.message = message
        self.quest = quest
        self.run = run
    }
}

nonisolated extension WorldStateComponentKind {
    /// A name changes only the text the HUD and menus show, not the cell.
    public static let questDisplayName = Self(
        rawValue: "questDisplayName", order: 54, affectsCellBuild: false
    )
}
