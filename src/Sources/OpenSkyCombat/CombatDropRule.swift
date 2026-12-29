// When a combat group gives up a target.
// See docs/skyrim/combat/detection-dialogue.md#when-a-group-drops-a-target.

import OpenSkyPerceptionInterface

/// What the group's check asks about one target.
nonisolated struct CombatDropFacts: Equatable, Sendable {
    var record = CombatTargetRecord()
    /// Gone, dead, disabled, unconscious, or an essential actor that is down.
    var isGone = false
    var isGroupSearching = false
    /// A member other than the player has it as its current target.
    var hasEngagedMember = false
    /// The distance from the target to the nearest member that counts.
    var nearestMember = Float.infinity
    /// At least one member flees, and none is left that does not.
    var everyoneFlees = false
}

nonisolated enum CombatDropRule {
    static let firstCheckSeconds: Float = 0.5
    static let checkSeconds: Float = 1
    static let lostSeconds: Float = 30
    static let engagedLostSeconds: Float = 60
    static let memberRadius: Float = 4096

    static func drops(_ facts: CombatDropFacts, maximumPoints: Float) -> Bool {
        if facts.isGone || facts.isGroupSearching && facts.record.points >= maximumPoints {
            return true
        }
        guard facts.record.phase == .lost else { return false }
        if facts.everyoneFlees || !facts.hasEngagedMember {
            return facts.record.lostSeconds > lostSeconds
        }
        return facts.record.lostSeconds > engagedLostSeconds
            && facts.nearestMember > memberRadius
    }
}
