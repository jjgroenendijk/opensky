// What a guard does about the player's bounty. A guard is a member of the `GFAC`
// faction (`IsGuardFaction`) whose `CRIF` names the crime faction; all 463 such
// NPC_ records on this install confirm it. `CRVA` flags choose arrest or attack
// (<https://ck.uesp.net/wiki/Faction>). "High enough" is `iAttackOnSightViolent`,
// 2999 (<https://ck.uesp.net/wiki/Category:Settings>). See docs/skyrim/crime/guard-response.md.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

/// One guard the session can see, reduced to what the confrontation decision
/// reads.
nonisolated struct GuardCandidate: Equatable, Sendable {
    let guardKey: ReferenceKey
    let crimeFaction: ReferenceKey
    /// Whether the perception pass has the player at `detected` for this guard.
    let detectsPlayer: Bool
    /// World-space distance to the player.
    let distance: Float
}

/// What one tick of guard response asks the session to do.
nonisolated enum GuardAction: Equatable, Sendable {
    /// Walk toward the player: the guard has seen a bounty worth an arrest and
    /// is not yet close enough to speak.
    case pursue(guardKey: ReferenceKey, crimeFaction: ReferenceKey)
    /// Open the arrest conversation now.
    case confront(guardKey: ReferenceKey, crimeFaction: ReferenceKey, bounty: Int32)
}

/// Session state for guard response: who is mid-confrontation, who was just
/// dealt with, and which factions count the player as an enemy or seek the arrest.
///
/// Session state rather than a component, for the reason `assaultedActors`
/// is: it answers "what happened in this encounter", and a reloaded save starts
/// every encounter from the ledger. Recorded in docs/skyrim/crime/guard-response.md.
nonisolated struct GuardResponseState: Equatable, Sendable {
    /// How close a guard has to be to open the conversation, in world units.
    /// The interaction ray's reach, so a guard speaks from where the player
    /// could have spoken to it.
    static let confrontDistance: Float = InteractionRay.defaultMaximumDistance
    /// How near a guard must be to send the arrest event, in world units.
    static let arrestEventDistance: Float = 500
    /// Game seconds a guard waits before confronting again after a
    /// confrontation that could not run — no dialogue index, another menu in
    /// the way. One game hour, this engine's number. A conversation the player
    /// walks out of is not this case: UESP records that "If you cancel the
    /// dialogue when guards attempt to arrest you, they will attack you"
    /// (<https://en.uesp.net/wiki/Skyrim:Crime>), which is `resist`.
    static let reconfrontGameSeconds: Double = 3600

    /// The guard currently in the arrest conversation, and its faction.
    private(set) var active: GuardAction?
    /// Game time before which each guard will not confront again.
    private(set) var cooldownUntil: [ReferenceKey: Double] = [:]
    /// Crime factions that count the player as an enemy, with the game time of the last
    /// crime. It ends `enemyGameSeconds` later.
    private(set) var enemySince: [ReferenceKey: Double] = [:]
    static let enemyGameSeconds: Double = 24 * 3600
    /// Crime factions that seek the arrest: their guards attack at once. The value is the
    /// play time at which it began.
    private(set) var soughtSince: [ReferenceKey: Double] = [:]
    /// Play seconds after which a faction needs a guard in the fight to go on seeking.
    static let seekPlaySeconds: Double = 300
    /// The factions the player gave up to. They seek the arrest again when it draws.
    private(set) var surrenderedTo: Set<ReferenceKey> = []

    var seeking: Set<ReferenceKey> {
        Set(soughtSince.keys)
    }

    /// What to do this tick. At most one confrontation at a time, with the nearest
    /// eligible guard. An attack-on-sight guard is skipped: it is already hostile.
    func actions(
        guards: [GuardCandidate],
        bounty: (ReferenceKey) -> CrimeLedgerEntry?,
        values: (ReferenceKey) -> Faction.CrimeValues?,
        settings: CrimeSettings = .vanilla,
        now: Double
    ) -> [GuardAction] {
        guard active == nil else { return [] }
        let eligible = guards.filter { guardView in
            guard
                guardView.detectsPlayer,
                soughtSince[guardView.crimeFaction] == nil,
                (cooldownUntil[guardView.guardKey] ?? -.infinity) <= now
            else { return false }
            let response = CrimeResponsePolicy.response(
                bounty(guardView.crimeFaction),
                values: values(guardView.crimeFaction),
                settings: settings
            )
            return if case .confront = response {
                true
            } else {
                false
            }
        }
        .sorted {
            $0.distance < $1.distance
                || ($0.distance == $1.distance && $0.guardKey < $1.guardKey)
        }
        guard let nearest = eligible.first else { return [] }
        if nearest.distance <= Self.confrontDistance {
            return [.confront(
                guardKey: nearest.guardKey,
                crimeFaction: nearest.crimeFaction,
                bounty: bounty(nearest.crimeFaction)?.gold ?? 0
            )]
        }
        return [.pursue(guardKey: nearest.guardKey, crimeFaction: nearest.crimeFaction)]
    }

    /// Records that a confrontation opened.
    mutating func begin(_ action: GuardAction) {
        guard case .confront = action else { return }
        active = action
    }

    /// Ends the open confrontation. A settled one (paid or jailed) needs no
    /// cooldown, because the bounty it was about is gone; one that could not
    /// run holds that guard off for `reconfrontGameSeconds`.
    mutating func end(settled: Bool, now: Double) {
        if case let .confront(guardKey, _, _) = active, !settled {
            cooldownUntil[guardKey] = now + Self.reconfrontGameSeconds
        }
        active = nil
    }

    /// The player refused arrest: every guard of that faction turns hostile.
    mutating func resist(_ crimeFaction: ReferenceKey, now: Double, playTime: Double) {
        markEnemy(crimeFaction, now: now)
        seekArrest(crimeFaction, playTime: playTime)
        end(settled: true, now: now)
    }

    mutating func markEnemy(_ crimeFaction: ReferenceKey, now: Double) {
        enemySince[crimeFaction] = now
    }

    mutating func seekArrest(_ crimeFaction: ReferenceKey, playTime: Double) {
        soughtSince[crimeFaction] = playTime
    }

    mutating func endSeeking(_ crimeFaction: ReferenceKey) {
        soughtSince[crimeFaction] = nil
    }

    /// The player gave up to guards of `factions`, which stop to seek the arrest.
    mutating func surrender(to factions: Set<ReferenceKey>) {
        surrenderedTo.formUnion(factions)
        for faction in factions {
            soughtSince[faction] = nil
        }
    }

    /// The player draws again after a surrender.
    mutating func resume(playTime: Double) {
        for faction in surrenderedTo where enemySince[faction] != nil {
            seekArrest(faction, playTime: playTime)
        }
        surrenderedTo = []
    }

    mutating func clearSurrender() {
        surrenderedTo = []
    }

    /// The faction's last crime is gone, so it is no enemy and seeks no arrest.
    mutating func forgive(_ crimeFaction: ReferenceKey) {
        enemySince[crimeFaction] = nil
        soughtSince[crimeFaction] = nil
        surrenderedTo.remove(crimeFaction)
    }

    /// The factions whose enemy time ran out at `now`.
    func expiredEnemies(now: Double) -> [ReferenceKey] {
        enemySince.filter { $0.value + Self.enemyGameSeconds <= now }.keys.sorted()
    }

    /// The factions that stop to seek the arrest now.
    func endedSeeking(playTime: Double, guardFights: () -> Bool) -> [ReferenceKey] {
        soughtSince.filter { faction, since in
            enemySince[faction] == nil
                || (playTime - since >= Self.seekPlaySeconds && !guardFights())
        }.keys.sorted()
    }

    /// Drops every cooldown and resistance, for a new game or a dev reset.
    mutating func reset() {
        self = GuardResponseState()
    }
}
