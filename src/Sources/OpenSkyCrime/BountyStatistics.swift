// The game's own bounty statistics, kept on its "bounty changed" event. See
// docs/skyrim/crime/reports.md, Statistics.

import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyGameData

/// Turns one change of the player's bounty with one faction into stat commands.
nonisolated enum BountyStatistics {
    /// The hidden per-hold statistic each vanilla hold faction keeps.
    static let holdStatistics: [String: String] = [
        "CrimeFactionEastmarch": "Eastmarch Bounty",
        "CrimeFactionFalkreath": "Falkreath Bounty",
        "CrimeFactionHaafingar": "Haafingar Bounty",
        "CrimeFactionHjaalmarch": "Hjaalmarch Bounty",
        "CrimeFactionPale": "The Pale Bounty",
        "CrimeFactionReach": "The Reach Bounty",
        "CrimeFactionRift": "The Rift Bounty",
        "CrimeFactionOrcs": "Tribal Orcs Bounty",
        "CrimeFactionWhiterun": "Whiterun Bounty",
        "CrimeFactionWinterhold": "Winterhold Bounty"
    ]

    /// The commands for a bounty that went from `old` to `new`. A faction that does
    /// not track crime, or carries the hidden flag, changes nothing.
    static func commands(
        editorID: String?, counts: Bool, old: Int32, new: Int32
    ) -> [CrimeCommand] {
        guard counts, old != new else { return [] }
        var commands: [CrimeCommand] = []
        if let editorID, let statistic = holdStatistics[editorID] {
            commands.append(.setStat(statistic, to: new))
        }
        if new > old {
            commands.append(.raiseStat("Largest Bounty", to: new))
            commands.append(.incrementStat("Total Lifetime Bounty", by: new - old))
        }
        return commands
    }
}

extension CrimeCoordinator {
    /// The "bounty changed" event, whoever changed it: a crime, a fine, or a script.
    func countBountyChange(of faction: ReferenceKey, from old: Int32, to new: Int32) {
        let record = reporter?.runtime.factions.faction(key: faction)?.faction
        pendingCommands += BountyStatistics.commands(
            editorID: record?.editorID,
            counts: record.map { $0.tracksCrime && !$0.flags.contains(.hiddenFromNPC) } ?? false,
            old: old, new: new
        )
    }
}
