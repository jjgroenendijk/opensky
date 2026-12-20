// The guard and arrest half of the Papyrus world seam: an actor's crime faction,
// whether it is a guard, whether the player can pay, and the two ways an arrest
// ends. Writes go through `CrimeArrest`.
// See docs/skyrim/scripting/papyrus-activation.md and docs/skyrim/crime/guard-response.md.

import Foundation
public import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface

/// Guard and arrest operations a Papyrus native may perform.
@MainActor
public protocol PapyrusWorldGuardBridge {
    /// The crime faction `actor` reports to — its `CRIF` — as `.some(nil)` when
    /// it names none, or nil for a session with no faction data.
    ///
    /// "Obtains the Faction this actor reports it's crimes to."
    /// (<https://ck.uesp.net/wiki/GetCrimeFaction_-_Actor>)
    func crimeFaction(ofActor actor: ReferenceKey) -> ReferenceKey??

    /// Whether `actor` is a guard, or nil for a session with no faction data.
    ///
    /// "Is this actor a guard?" (<https://ck.uesp.net/wiki/IsGuard_-_Actor>)
    /// A guard is a member of the `GFAC` faction that reports to a crime
    /// faction; see `GuardRecognition`.
    func isGuard(_ actor: ReferenceKey) -> Bool?

    /// "Checks to see if the player can pay the crime gold for this faction."
    /// (<https://ck.uesp.net/wiki/CanPayCrimeGold_-_Faction>) Nil for a session
    /// with no crime runtime.
    func canPayCrimeGold(to faction: ReferenceKey) -> Bool?

    /// Runs one arrest outcome, or nil for a session with no crime runtime.
    func settleArrest(
        with faction: ReferenceKey,
        _ outcome: ArrestOutcome
    ) -> Result<ArrestSettlement, ArrestRefusal>?

    /// `Game.ServeTime` (<https://ck.uesp.net/wiki/ServeTime_-_Game>). False when the
    /// player is not in jail, nil for a session with no crime runtime.
    func serveTime() -> Bool?
}

extension PapyrusWorldStateBridge.Guards {
    public func crimeFaction(ofActor actor: ReferenceKey) -> ReferenceKey?? {
        guard let profile = bridge.natives.faction.socialProfile(actor) else { return nil }
        return .some(profile.crimeFaction)
    }

    public func isGuard(_ actor: ReferenceKey) -> Bool? {
        guard
            let profile = bridge.natives.faction.socialProfile(actor),
            let runtime = bridge.natives.faction.runtime(actor)
        else { return nil }
        return GuardRecognition.policedFaction(
            of: profile,
            guardFaction: runtime.factions.guardFactionKey
        ) != nil
    }

    public func canPayCrimeGold(to faction: ReferenceKey) -> Bool? {
        bridge.natives.crime.arrestSession?()?.canPayCrimeGold(to: faction)
    }

    public func settleArrest(
        with faction: ReferenceKey,
        _ outcome: ArrestOutcome
    ) -> Result<ArrestSettlement, ArrestRefusal>? {
        bridge.natives.crime.arrestSession?()?.settleArrest(with: faction, outcome)
    }

    public func serveTime() -> Bool? {
        bridge.natives.crime.arrestSession?()?.serveSentence()
    }
}

extension PapyrusWorldStateBridge.Guards: PapyrusWorldGuardBridge {}
