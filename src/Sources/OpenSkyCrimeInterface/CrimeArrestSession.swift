// The session half of an arrest: clock, placement, streamer and guard state.
// The Papyrus bridge reaches it here; the game controller implements it.
// See docs/skyrim/crime/guard-response.md.

import Foundation
public import OpenSkyFormatsESM

/// Which way an arrest ends.
nonisolated public enum ArrestOutcome: Equatable, Sendable {
    /// Pay the bounty in gold. `goToJail` moves the player to the faction's
    /// exterior jail marker afterwards, as `PlayerPayCrimeGold`'s parameter of
    /// that name documents: "The player is not actually put in jail, but moved
    /// to the spot where you'd be if you served time and were released from
    /// jail" (<https://ck.uesp.net/wiki/PlayerPayCrimeGold_-_Faction>).
    case pay(removeStolen: Bool, goToJail: Bool)
    /// Serve the sentence. `removeInventory` false keeps the player's belongings on them,
    /// and `realJail` hides their quest items for the stay (`SendPlayerToJail`'s
    /// `abRemoveInventory` and `abRealJail`).
    case jail(removeInventory: Bool = true, realJail: Bool = true)
}

/// An arrest outcome run to completion by the session.
@MainActor
public protocol CrimeArrestSession: AnyObject {
    /// Whether the player can pay `faction`'s bounty, or nil for a session with
    /// no crime runtime.
    func canPayCrimeGold(to faction: ReferenceKey) -> Bool?

    /// Runs `outcome` against `faction`'s bounty: the ledger and inventory
    /// through `CrimeArrest`, then the clock and the player's placement.
    ///
    /// - Returns: the settlement or the refusal, or nil for a session with no
    ///   crime runtime.
    func settleArrest(
        with faction: ReferenceKey,
        _ outcome: ArrestOutcome
    ) -> Result<ArrestSettlement, ArrestRefusal>?

    /// `Game.ServeTime`: serves the jail sentence. False when the player is not in jail.
    func serveSentence() -> Bool
}

extension CrimeArrestSession {
    public func serveSentence() -> Bool {
        false
    }
}
