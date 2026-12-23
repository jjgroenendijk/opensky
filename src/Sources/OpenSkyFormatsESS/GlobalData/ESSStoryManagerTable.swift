// Table 107: what the story manager waits for. Layout:
// docs/skyrim/formats/ess.md#story-manager-tables.

import Foundation

/// An event's members have a type but no name, so only the count of the events is kept.
nonisolated public struct ESSStoryManagerTable: Equatable, Sendable {
    public let queuedEvents: Int
    public let startingQuests: [ESSRefID]
    public let runningQuests: [ESSRefID]
    public let stoppingQuests: [ESSRefID]
    public let pendingFragments: Int
    /// The start-game pass of the new game is done.
    public let isNewGamePassDone: Bool

    static func decode(_ data: Data) throws(ESSError) -> Self {
        var reader = ESSReader(data)
        let priority = try skipEvents(&reader)
        let others = try skipEvents(&reader)
        return try Self(
            queuedEvents: priority + others,
            startingQuests: quests(&reader),
            runningQuests: quests(&reader),
            stoppingQuests: quests(&reader),
            pendingFragments: skipFragments(&reader),
            isNewGamePassDone: reader.uint8("start-game pass mark") != 0
        )
    }

    private static func skipEvents(_ reader: inout ESSReader) throws(ESSError) -> Int {
        let count = try reader.count32("story events", minimumElementSize: 12)
        for _ in 0 ..< count {
            _ = try reader.uint32("story event number")
            _ = try reader.uint32("story event code")
            let members = try reader.count32("story event members", minimumElementSize: 7)
            for _ in 0 ..< members {
                try skipMember(&reader)
            }
        }
        return count
    }

    private static func skipMember(_ reader: inout ESSReader) throws(ESSError) {
        switch try reader.uint32("story event member type") {
        case 0, 1, 2, 4: _ = try reader.refID("story event member")
        case 3: _ = try reader.uint32("story event number value")
        default: throw .invalidValue(context: "story event member type")
        }
    }

    private static func quests(_ reader: inout ESSReader) throws(ESSError) -> [ESSRefID] {
        let count = try reader.count32("story manager quests", minimumElementSize: 3)
        var quests: [ESSRefID] = []
        for _ in 0 ..< count {
            try quests.append(reader.refID("story manager quest"))
        }
        return quests
    }

    private static func skipFragments(_ reader: inout ESSReader) throws(ESSError) -> Int {
        var fragments = 0
        for _ in try 0 ..< reader.count("quests with fragments", minimumElementSize: 4) {
            _ = try reader.refID("quest with fragments")
            let count = try reader.count("pending fragments", minimumElementSize: 8)
            for _ in 0 ..< count {
                _ = try reader.uint32("fragment stage")
                _ = try reader.uint32("fragment log entry")
            }
            fragments += count
        }
        return fragments
    }
}

nonisolated extension ESSFile {
    public func storyManager() throws(ESSError) -> ESSStoryManagerTable? {
        guard let table = globalData(.questStaticData) else { return nil }
        return try ESSStoryManagerTable.decode(table.data)
    }
}
