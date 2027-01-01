// The crime side of a yield: a surrender to guards, crimes that a yield deletes, and the
// "being arrested" mark. See docs/skyrim/crime/violent-crimes.md.

import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData

/// The player's latest reported assault or murder.
struct ReportedViolence: Equatable {
    let id: Int
    var crime: AlarmCrime
}

extension CrimeCoordinator {
    /// A yield sets aside, and may delete, the player's crimes of these last seconds of play.
    static let yieldCrimeSeconds: Double = 10

    /// The player gives up to `guards`. Each that seeks the arrest, or stands beside one that
    /// does, comes to arrest.
    /// - Returns: false when no faction of `guards` seeks the arrest.
    public func surrender(to guards: [ReferenceKey]) -> Bool {
        let seeking = Set(guards.compactMap(policedFaction)).intersection(self.guards.seeking)
        guard !seeking.isEmpty else { return false }
        self.guards.surrender(to: seeking)
        alarm.answering[.player] = nil
        alarm.answers[.player] = nil
        for key in guards.sorted() {
            _ = alarm.endAlert(of: key)
            takeUpViolence(key)
        }
        refreshGuardHostility()
        return true
    }

    /// A guard takes up the latest violent crime, unless its faction ignores that kind.
    private func takeUpViolence(_ guardKey: ReferenceKey) {
        guard
            var violence = lastViolentCrime, let faction = policedFaction(of: guardKey),
            !doesIgnore(violence.crime.kind, faction)
        else { return }
        if let current = alarm.crimes[violence.id] {
            guard
                current.takenBy == nil
                || alarm.witnesses[guardKey]?.crimes.contains(violence.id) != true
            else { return }
            violence.crime.faction = current.faction
        }
        violence.crime.takenBy = nil
        alarm.crimes[violence.id] = violence.crime
        AlarmSteps(owner: self).join(guardKey, crime: violence.id)
        if let taken = alarm.crimes[violence.id] {
            lastViolentCrime?.crime = taken
        }
    }

    func doesIgnore(_ kind: CrimeKind, _ faction: ReferenceKey) -> Bool {
        guard
            let flag = kind.ignoreFlag,
            let record = reporter?.runtime.factions.faction(key: faction)?.faction
        else { return false }
        return record.flags.contains(flag)
    }

    /// The player draws its weapons after a surrender.
    public func resumeResistance() {
        guard !guards.surrenderedTo.isEmpty else { return }
        guards.resume(playTime: playSeconds)
        refreshGuardHostility()
    }

    /// Whether the player committed a crime against `key` in the last seconds.
    public func isRecentVictim(_ key: ReferenceKey) -> Bool {
        alarm.crimes.values.contains { isRecent($0, against: [key]) }
            || pendingReports.contains {
                $0.victim == key && $0.age <= Self.yieldCrimeSeconds
            }
    }

    private func isRecent(_ crime: AlarmCrime, against members: Set<ReferenceKey>) -> Bool {
        guard crime.criminal == .player, let victim = crime.victim else { return false }
        return members.contains(victim) && playSeconds - crime.raisedAt <= Self.yieldCrimeSeconds
    }

    /// Deletes the player's newest crimes against `members`, which made peace. Gold and
    /// stats stay.
    public func forgiveCrimes(against members: [ReferenceKey]) {
        let members = Set(members)
        let forgiven = alarm.crimes.filter { isRecent($0.value, against: members) }
        let reports = pendingReports.filter { report in
            report.age <= Self.yieldCrimeSeconds && report.victim.map(members.contains) == true
        }
        guard !forgiven.isEmpty || !reports.isEmpty else { return }
        pendingReports.removeAll { reports.contains($0) }
        for report in reports {
            dropHeldCrime(report.held)
        }
        forget(Set(forgiven.keys))
        let victims = Set(forgiven.values.compactMap(\.victim) + reports.compactMap(\.victim))
        for victim in victims {
            _ = alarm.endAlert(of: victim)
        }
        let factions = Set(forgiven.values.map(\.faction) + reports.map(\.faction))
        for faction in factions.sorted()
            where !heldCrimes.contains(where: { $0.faction == faction })
        {
            forgiveFaction(faction)
        }
        refreshGuardHostility()
    }

    private func forgiveFaction(_ faction: ReferenceKey) {
        guards.forgive(faction)
        pendingCommands.append(.setPlayerEnemy(false, of: faction))
    }

    /// Takes the crimes `ids` out of every memory. A package that held nothing else ends.
    private func forget(_ ids: Set<Int>) {
        for (key, witness) in alarm.witnesses where !ids.isDisjoint(with: witness.crimes) {
            var witness = witness
            witness.crimes.removeAll(where: ids.contains)
            if witness.crimes.isEmpty {
                AlarmSteps(owner: self).finish(key)
            } else {
                alarm.witnesses[key] = witness
            }
        }
        for id in ids {
            alarm.crimes[id] = nil
        }
        if let last = lastViolentCrime, ids.contains(last.id) {
            lastViolentCrime = nil
        }
        alarm.releaseAnswering()
    }

    // MARK: - Seeking the arrest

    /// The player's reported assault or murder: the faction is an enemy and seeks the arrest.
    func startSeeking(for faction: ReferenceKey) {
        guards.markEnemy(faction, now: world.gameSeconds ?? 0)
        guards.seekArrest(faction, playTime: playSeconds)
        guards.clearSurrender()
        pendingCommands.append(.setPlayerEnemy(true, of: faction))
        refreshGuardHostility()
    }

    /// Notes a raised crime as the latest violent one, and makes its victim angry.
    func noteReported(_ id: Int, victim: ReferenceKey?) {
        guard
            let crime = alarm.crimes[id], crime.criminal == .player,
            crime.kind == .assault || crime.kind == .murder
        else { return }
        lastViolentCrime = ReportedViolence(id: id, crime: crime)
        if crime.kind == .assault, let victim, !world.isDead(victim) {
            alarm.alert(victim, owesGold: crime.gold > 0)
        }
    }

    var isGuardFightingPlayer: Bool {
        world.playerCombatTargets().contains { policedFaction(of: $0) != nil }
    }

    func settleSeeking() {
        guard !guards.soughtSince.isEmpty else { return }
        let ended = guards.endedSeeking(playTime: playSeconds) { isGuardFightingPlayer }
        for faction in ended {
            guards.endSeeking(faction)
        }
    }

    // MARK: - The "being arrested" mark

    /// `StopCombatAlarm` on the player.
    public func markBeingArrested() {
        lastViolentCrime = nil
        guards.clearSurrender()
        hasEscapedJail = false
        alarm.answering[.player] = nil
        alarm.answers[.player] = nil
        isBeingArrested = true
        reporter?.runtime.dropGuardCrimes { _ in true }
        GuardSteps(owner: self).releasePursuers(except: nil)
    }

    /// While the mark is on, each loaded actor drops what it holds against the player.
    func stepBeingArrested() {
        guard isBeingArrested else { return }
        for key in world.livingActors().map(\.key).sorted() {
            let known = (alarm.witnesses[key]?.crimes ?? []).compactMap { alarm.crimes[$0] }
                .filter { $0.criminal == .player }
            for faction in Set(known.map(\.faction)).sorted() {
                forgiveFaction(faction)
            }
            _ = alarm.endAlert(of: key)
            if
                let own = world.socialProfile(of: key)?.crimeFaction,
                guards.soughtSince[own] != nil
            {
                guards.endSeeking(own)
            }
            if !known.isEmpty {
                AlarmSteps(owner: self).finish(key)
            }
        }
    }
}
