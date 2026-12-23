public import OpenSkyFormatsESM

/// One change to the world outside the crime domain.
nonisolated public enum CrimeCommand: Equatable, Sendable {
    /// A HUD notice, such as a bounty added or cleared.
    case showNotice(String)
    /// The guards' hostility from the player's bounties, for the faction derivation.
    case applyGuardHostility(GuardCrimeHostility)
    /// A crime stat on the journal's Stats page, such as "Times Jailed".
    case incrementStat(String, by: Int32)
    /// Sets a stat to `value`, up or down, such as a hold's hidden bounty stat.
    case setStat(String, to: Int32)
    /// Raises a stat to `value` when it is lower, such as "Largest Bounty".
    case raiseStat(String, to: Int32)
    /// An actor says its line of this `DIAL` subtype to the player, such as a trespass
    /// warning (`TRES`) or a caught pickpocket's line (`PICC`).
    case sayTopic(String, by: ReferenceKey)
    /// The player stole this much from a faction: Papyrus `GetStolenItemValueCrime`
    /// counts the witnessed thefts and `GetStolenItemValueNoCrime` the others.
    case stoleFromFaction(ReferenceKey, value: Int64, witnessed: Bool)
    /// The faction starts, or stops, to keep the player as an enemy.
    case setPlayerEnemy(Bool, of: ReferenceKey)
    /// A guard settled the pickpocket catches charged to this crime faction. A forgotten
    /// catch also ends the victim's two-day refusal.
    case settlePickpocketCatches(ReferenceKey, forgotten: Bool)
}
