// Carries out the alarm: it reads each hearer from the world, runs the rules in
// `CrimeAlarmRules`, and moves, speaks, and fights for the result.
// See docs/skyrim/crime/reports.md#the-alarm.

public import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import simd

extension CrimeCoordinator {
    /// A seen crime's alarm. Those of `direct` that detect the criminal and mind the crime get
    /// it at any distance. So does the victim.
    func raiseAlarm(
        _ event: CrimeEvent, faction: ReferenceKey, gold: Int32, direct: [ReferenceKey]
    ) {
        let id = alarm.add(event, faction: faction, gold: gold, at: playSeconds)
        noteReported(id, victim: event.victim)
        let detecting = Set(reporter?.witnesses.witnesses(of: event.perpetrator) ?? [])
        for key in direct where key != event.perpetrator && key != .player && !world.isDead(key)
            && (isVictim(key, of: event)
                || detecting.contains(key) && (owns(key, id) || minds(key, event, faction)))
        {
            AlarmSteps(owner: self).join(key, crime: id)
        }
        AlarmSteps(owner: self).broadcast(id)
    }

    /// A caller of a trespass alarm is a witness like any other.
    private func isVictim(_ key: ReferenceKey, of event: CrimeEvent) -> Bool {
        event.victim == key && event.kind != .trespass
    }

    /// The victim of a theft gets the alarm at once.
    private func owns(_ key: ReferenceKey, _ crime: Int) -> Bool {
        alarm.crimes[crime].map { AlarmSteps(owner: self).mayTakeBack(key, $0) } == true
    }

    /// Whether `key` cares about `faction`, and its own crime faction charges the crime.
    private func minds(
        _ key: ReferenceKey, _ event: CrimeEvent, _ faction: ReferenceKey
    ) -> Bool {
        guard let own = world.socialProfile(of: key)?.crimeFaction, !doesIgnore(event.kind, own)
        else { return false }
        return own == faction || owners.sharedCrimeFactions(of: own).contains(faction)
    }

    /// One tick of `seconds` real time for every Alarm package.
    func advanceAlarms(by seconds: Double) {
        AlarmSteps(owner: self).advanceAlarms(by: seconds)
    }
}

extension CrimeCoordinator {
    /// A theft or a caught pickpocket by the player sets or clears the theft mark.
    func noteTheftMark() {
        AlarmSteps(owner: self).noteTheftMark()
    }

    /// A caught pickpocket: the target says its line and fights, also when the crime
    /// costs nothing.
    func reactToPickpocket(_ event: CrimeEvent, outcome: CrimeOutcome) {
        AlarmSteps(owner: self).reactToPickpocket(event, outcome: outcome)
    }

    public func isAngry(_ key: ReferenceKey) -> Bool {
        alarm.angry.contains(key)
    }

    public var reportsPlayerCrimes: Bool {
        reporter?.runtime.reportsPlayerCrimes ?? false
    }

    public func cares(_ witness: ReferenceKey, aboutCrimeAgainst victim: ReferenceKey) -> Bool {
        guard
            world.commander(of: victim) == nil,
            let faction = world.socialProfile(of: victim)?.crimeFaction,
            let own = world.socialProfile(of: witness)?.crimeFaction
        else { return false }
        return own == faction || owners.sharedCrimeFactions(of: own).contains(faction)
    }

    public func hasReportedAttack(on victim: ReferenceKey, by attacker: ReferenceKey) -> Bool {
        attacker == .player
            ? assaultedActors.contains(victim)
            : actorFirstStrikes.contains(ActorStrike(aggressor: attacker, target: victim))
    }

    /// The combat of `key` was stopped, which ends its anger at the player.
    public func endAlert(of key: ReferenceKey) {
        if alarm.endAlert(of: key) {
            refreshGuardHostility()
        }
    }

    public func forgetSeenCrimes(by witness: ReferenceKey) {
        AlarmSteps(owner: self).finish(witness)
    }

    /// A script reset `victim`: the crimes against it and its anger go. Bounties stay.
    public func forgetCrimes(against victim: ReferenceKey) {
        assaultedActors.remove(victim)
        struckWithoutKiller.remove(victim)
        assaultBlows[victim] = nil
        countedAssaults.remove(victim)
        murders[victim] = nil
        pendingReports.removeAll { $0.victim == victim }
        actorFirstStrikes = actorFirstStrikes.filter { $0.target != victim }
        alarm.crimes = alarm.crimes.filter { $0.value.victim != victim }
        endAlert(of: victim)
        dropHeldCrimes(against: victim)
    }
}

extension CrimeCoordinator {
    public var alarmReadout: CrimeAlarmReadout {
        AlarmSteps(owner: self).alarmReadout
    }
}

extension CrimeCoordinator {
    /// Runs the alarm: who hears a crime, who joins, takes back, or pursues.
    struct AlarmSteps {
        let owner: CrimeCoordinator

        func advanceAlarms(by seconds: Double) {
            let world = owner.world
            owner.alarm.dropUnheldCrimes()
            guard !owner.alarm.witnesses.isEmpty || !owner.alarm.fighters.isEmpty else { return }
            let feet = Dictionary(
                world.livingActors().map { ($0.key, $0.feet) },
                uniquingKeysWith: { first, _ in first }
            )
            for key in owner.alarm.witnesses.keys.sorted() {
                guard let witness = owner.alarm.witnesses[key] else { continue }
                if world.isDead(key) || feet[key] == nil {
                    finish(key)
                    continue
                }
                switch witness.role {
                case .takeBack: stepTakeBack(key, witness, seconds: seconds, feet: feet[key])
                case .pursue: stepPursuit(key, witness, seconds: seconds)
                case .fight, .done, .flee: finish(key)
                }
            }
            dropSettledFights(living: feet)
        }

        func broadcast(_ id: Int) {
            let world = owner.world
            guard
                let crime = owner.alarm.crimes[id], crime.takenBy == nil,
                let origin = criminalFeet(crime.criminal)
            else { return }
            let followers = Set(world.playerFollowers())
            for observer in world.livingActors() {
                let key = observer.key
                guard
                    key != crime.criminal, key != .player, !followers.contains(key),
                    runsNoOtherAlarm(key, criminal: crime.criminal, crime: id),
                    !world.isInCombat(key),
                    let current = owner.alarm.crimes[id],
                    CrimeAlarmRules.hears(
                        hearer(key, distance: simd_distance(observer.feet, origin), crime: current),
                        current
                    )
                else { continue }
                join(key, crime: id)
            }
        }

        /// An actor already running an alarm against another criminal, or holding this
        /// crime, does not hear it again.
        func runsNoOtherAlarm(_ key: ReferenceKey, criminal: ReferenceKey, crime: Int) -> Bool {
            guard let witness = owner.alarm.witnesses[key] else { return true }
            return !witness.crimes.contains(crime) && owner.alarm.criminal(of: witness) == criminal
        }

        func hearer(_ key: ReferenceKey, distance: Float, crime: AlarmCrime) -> AlarmHearer {
            let world = owner.world
            let profile = world.socialProfile(of: key)
            let crimeFaction = profile?.crimeFaction
            return AlarmHearer(
                distance: distance,
                policedFaction: owner.policedFaction(of: key),
                crimeFaction: crimeFaction,
                sharedCrimeFactions: crimeFaction.map(owner.owners.sharedCrimeFactions(of:)) ?? [],
                isHostile: isHostile(key, toward: crime.criminal, profile: profile)
            )
        }

        func isHostile(
            _ key: ReferenceKey, toward criminal: ReferenceKey, profile: ActorSocialProfile?
        ) -> Bool {
            let world = owner.world
            guard let profile else { return false }
            let terms = world.alarmReaction(of: key, toward: criminal)
            var reaction = CrimeAlarmRules.reaction(
                relationship: terms?.relationship, faction: terms?.faction
            )
            if
                criminal == .player,
                let faction = profile.crimeFaction, owner.guards.enemySince[faction] != nil
            {
                reaction = .enemy
            }
            return CrimeAlarmRules.isHostile(
                aggression: profile.aiData.aggression,
                reaction: reaction,
                isAngry: criminal == .player && owner.alarm.angry.contains(key),
                criminalTargetsWitness: criminal != .player && owner.alarm.crimes.values.contains {
                    $0.criminal == criminal && $0.victim == key
                },
                isMarked: world.isAttackedOnSight(criminal)
            )
        }

        func join(_ key: ReferenceKey, crime id: Int) {
            if let faction = owner.policedFaction(of: key) {
                guardTakes(key, crime: id, policing: faction)
                return
            }
            var witness = owner.alarm.witnesses[key] ?? AlarmWitness(crimes: [], role: .done)
            witness.crimes.append(id)
            owner.alarm.witnesses[key] = witness
            decide(key)
        }

        /// The first guard takes the crime, and moves its gold to its own faction when the
        /// two differ. With the count of answers full, the guard does no more than that
        /// (docs/skyrim/crime/reports.md#guards).
        func guardTakes(
            _ guardKey: ReferenceKey,
            crime id: Int,
            policing faction: ReferenceKey
        ) {
            guard
                var crime = owner.alarm.crimes[id], crime.takenBy == nil,
                crime.kind != .pickpocket || owner.world.canTakeCrime(guardKey)
            else { return }
            // Every guard that answers is a threat, also one past the cap.
            if crime.criminal != .player {
                owner.world.startFlight(of: crime.criminal, from: guardKey)
            }
            if faction != crime.faction, crime.criminal == .player {
                moveGold(of: crime, to: faction)
            }
            crime.takenBy = guardKey
            crime.faction = faction
            owner.alarm.crimes[id] = crime
            guard owner.alarm.answers[crime.criminal, default: 0] < CrimeAlarmRules.answerCap
            else { return }
            let isAttack = crime.criminal == .player && owner.world.isAttackedOnSight(.player)
            if !isAttack {
                owner.alarm.answers[crime.criminal, default: 0] += 1
                noteCrime(crime, of: guardKey)
            }
            owner.alarm.answering[crime.criminal, default: []].insert(guardKey)
            var witness = owner.alarm.witnesses[guardKey] ?? AlarmWitness(crimes: [], role: .pursue)
            witness.crimes.append(id)
            witness.role = .pursue
            owner.alarm.witnesses[guardKey] = witness
            // A guard fights a marked criminal and does not try to arrest.
            if crime.criminal != .player || owner.world.isAttackedOnSight(crime.criminal) {
                owner.alarm.fight(guardKey, against: crime.criminal)
                owner.refreshGuardHostility()
            }
            for (key, other) in owner.alarm.witnesses
                where key != guardKey && other.crimes.contains(id)
            {
                if other.role == .takeBack || other.role == .flee {
                    finish(key)
                }
            }
        }

        private func noteCrime(_ crime: AlarmCrime, of guardKey: ReferenceKey) {
            let world = owner.world
            guard
                crime.criminal == .player, !owner.isBeingArrested, !world.isDead(guardKey),
                !world.isUnconscious(guardKey), !world.isInCombat(guardKey)
            else { return }
            owner.reporter?.runtime.addCrime(crime.kind, to: guardKey)
        }

        func moveGold(of crime: AlarmCrime, to faction: ReferenceKey) {
            guard let reporter = owner.reporter, crime.gold > 0 else { return }
            reporter.modifyCrimeGold(by: -crime.gold, violent: crime.violent, of: crime.faction)
            reporter.modifyCrimeGold(by: crime.gold, violent: crime.violent, of: faction)
            if let index = owner.pendingReports.firstIndex(where: {
                $0.faction == crime.faction && $0.gold == crime.gold && $0.victim == crime.victim
            }) {
                owner.pendingReports[index].faction = faction
            }
            if
                crime.criminal == .player,
                let index = owner.heldCrimes.firstIndex(of: crime.held)
            {
                owner.heldCrimes[index].faction = faction
            }
        }

        func decide(_ key: ReferenceKey) {
            let world = owner.world
            guard let witness = owner.alarm.witnesses[key], witness.role != .pursue else { return }
            for id in witness.crimes where owner.alarm.crimes[id]?.takenBy == nil {
                broadcast(id)
            }
            guard let current = owner.alarm.witnesses[key] else { return }
            let views = current.crimes.compactMap { owner.alarm.crimes[$0] }.map { crime in
                AlarmCrimeView(
                    isTaken: crime.takenBy != nil,
                    mayTakeBack: !current.gaveUpTakingBack && crime.takenBy == nil
                        && mayTakeBack(key, crime),
                    fights: CrimeAlarmRules.isLesser(crime.kind)
                        ? isHostile(
                            key,
                            toward: crime.criminal,
                            profile: world.socialProfile(of: key)
                        )
                        : crime.victim == key,
                    alerts: crime.criminal == .player && crime.kind == .pickpocket
                        && crime.victim == key
                )
            }
            let decision = CrimeAlarmRules.decide(
                isGuard: false, crimes: views, theftMark: owner.alarm.theftMark.isSet
            )
            apply(decision, to: key)
        }
    }
}

extension CrimeCoordinator.AlarmSteps {
    /// The item's owner, or a member of the owning faction.
    func mayTakeBack(_ key: ReferenceKey, _ crime: AlarmCrime) -> Bool {
        let world = owner.world
        guard
            crime.criminal == .player, crime.kind == .theft, let owner = crime.victim
        else { return false }
        if owner == key {
            return true
        }
        let profile = world.socialProfile(of: key)
        return profile?.base.map(ReferenceKey.init(resolved:)) == owner
            || profile?.memberships.isMember(of: owner) == true
    }

    func apply(_ decision: (role: AlarmRole, angry: Bool), to key: ReferenceKey) {
        let world = owner.world
        guard
            var witness = owner.alarm.witnesses[key],
            let criminal = owner.alarm.criminal(of: witness)
        else {
            return
        }
        witness.role = decision.role
        witness.elapsed = 0
        owner.alarm.witnesses[key] = witness
        switch decision.role {
        case .fight:
            if decision.angry {
                let owed = witness.crimes.contains { (owner.alarm.crimes[$0]?.gold ?? 0) > 0 }
                owner.alarm.alert(key, owesGold: owed)
            } else {
                owner.alarm.fight(key, against: criminal)
            }
            owner.refreshGuardHostility()
        case .takeBack:
            world.suspendPackage(for: key)
            owner.pendingCommands.append(.sayTopic("STEA", by: key))
        case .pursue, .done, .flee:
            break
        }
        owner.lastAlarm = .decided(name: world.actorName(key), role: decision.role)
    }

    func stepTakeBack(
        _ key: ReferenceKey, _ witness: AlarmWitness, seconds: Double, feet: SIMD3<Float>?
    ) {
        let world = owner.world
        var witness = witness
        witness.elapsed += max(0, seconds)
        guard let player = world.playerFeet, let feet else { return }
        if simd_distance(feet, player) <= GuardResponseState.confrontDistance {
            takeBack(key, witness)
            return
        }
        guard witness.elapsed < CrimeAlarmRules.takeBackSeconds else {
            witness.gaveUpTakingBack = true
            owner.alarm.witnesses[key] = witness
            world.stopActor(key)
            world.resumePackage(for: key)
            decide(key)
            return
        }
        if CrimeCore.needsRepath(lastTarget: witness.lastTarget, player: player) {
            _ = world.moveActor(key, to: player)
            witness.lastTarget = player
        }
        owner.alarm.witnesses[key] = witness
    }

    /// The stolen items go back to the witness, and those crimes are deleted.
    func takeBack(_ key: ReferenceKey, _ witness: AlarmWitness) {
        let world = owner.world
        var returned = 0
        for id in witness.crimes {
            guard let crime = owner.alarm.crimes[id], mayTakeBack(key, crime) else { continue }
            for stack in crime.stolenStacks
                where world.giveBack(stack.item, count: stack.count, to: key)
            {
                returned += Int(stack.count)
            }
            owner.reporter?.modifyCrimeGold(
                by: -crime.gold,
                violent: crime.violent,
                of: crime.faction
            )
            owner.pendingReports.removeAll {
                $0.faction == crime.faction && $0.gold == crime.gold && $0.victim == crime
                    .victim
            }
            if crime.criminal == .player {
                owner.dropHeldCrime(crime.held)
            }
            owner.alarm.crimes[id] = nil
        }
        owner.lastAlarm = .tookBack(name: world.actorName(key), items: returned)
        finish(key)
    }

    func stepPursuit(_ key: ReferenceKey, _ witness: AlarmWitness, seconds: Double) {
        let world = owner.world
        guard let criminal = owner.alarm.criminal(of: witness) else {
            finish(key)
            return
        }
        if criminal != .player {
            if world.isDead(criminal) {
                finish(key)
            }
            return
        }
        let owed = witness.crimes.compactMap { owner.alarm.crimes[$0]?.faction }
            .contains { owner.crimeGold(of: $0) > 0 }
        guard owed else {
            finish(key)
            return
        }
        var witness = witness
        witness.sinceLine += max(0, seconds)
        if witness.sinceLine >= CrimeAlarmRules.pursueLineSeconds, !world.isDialogueOpen {
            witness.sinceLine = 0
            owner.pendingCommands.append(.sayTopic("PURS", by: key))
        }
        owner.alarm.witnesses[key] = witness
    }

    /// Ends a witness's package and hands it back to its schedule.
    func finish(_ key: ReferenceKey) {
        let world = owner.world
        guard let witness = owner.alarm.witnesses.removeValue(forKey: key) else { return }
        if witness.role == .pursue {
            owner.reporter?.runtime.dropGuardCrimes { $0 == key }
        }
        if witness.role == .takeBack {
            world.stopActor(key)
            world.resumePackage(for: key)
        }
        for id in witness.crimes where !owner.alarm.witnesses.values.contains(where: {
            $0.crimes.contains(id)
        }) {
            owner.alarm.crimes[id] = nil
        }
        owner.alarm.releaseAnswering()
    }

    /// A fight ends when either side is gone, or for the player once nothing is owed. A
    /// target angry about a crime that cost nothing fights on.
    func dropSettledFights(living: [ReferenceKey: SIMD3<Float>]) {
        let owesNothing = (owner.reporter?.runtime.ledger().totalGold ?? 0) <= 0
        var changed = false
        for (witness, criminals) in owner.alarm.fighters {
            let kept = criminals.filter { criminal in
                criminal == .player
                    ? !owesNothing || owner.alarm.unpaidAngry.contains(witness)
                    : living[criminal] != nil
            }
            guard living[witness] == nil || kept != criminals || kept.isEmpty else { continue }
            if living[witness] == nil || !kept.contains(.player) {
                _ = owner.alarm.endAlert(of: witness)
            }
            owner.alarm.fighters[witness] = living[witness] == nil || kept.isEmpty ? nil : kept
            changed = true
        }
        if changed {
            owner.refreshGuardHostility()
        }
    }

    func criminalFeet(_ criminal: ReferenceKey) -> SIMD3<Float>? {
        let world = owner.world
        return criminal == .player
            ? world.playerFeet
            : world.livingActors().first { $0.key == criminal }?.feet
    }

    func noteTheftMark() {
        let world = owner.world
        let day = Int((world.gameSeconds ?? 0) / 86400)
        owner.alarm.theftMark.note(day: day)
    }

    func reactToPickpocket(_ event: CrimeEvent, outcome: CrimeOutcome) {
        guard event.kind == .pickpocket, event.perpetrator == .player, let target = event.victim
        else { return }
        owner.pendingCommands.append(.sayTopic("PICC", by: target))
        owner.noteTheftMark()
        // A crime that cost gold raises its alarm as its report opens.
        guard outcome.gold <= 0 else { return }
        if let faction = outcome.faction, outcome.refusal != .playerCrimesNotReported {
            owner.raiseAlarm(event, faction: faction, gold: 0, direct: [target])
        } else if owner.policedFaction(of: target) == nil {
            owner.alarm.alert(target, owesGold: false)
            owner.refreshGuardHostility()
        }
    }

    var alarmReadout: CrimeAlarmReadout {
        let owners = owner.owners
        let world = owner.world
        var readout = CrimeAlarmReadout(
            witnesses: owner.alarm.witnesses.keys.sorted().compactMap { key in
                owner.alarm.witnesses[key].map {
                    CrimeAlarmReadout.Witness(
                        key: key, role: $0.role.rawValue,
                        criminal: owner.alarm.criminal(of: $0),
                        crimes: $0.crimes.count
                    )
                }
            },
            fighters: owner.alarm.fighters.keys.sorted().map {
                CrimeAlarmReadout.Fighter(
                    witness: $0, criminals: (owner.alarm.fighters[$0] ?? []).sorted()
                )
            },
            angry: owner.alarm.angry.sorted(),
            theftMarkDay: owner.alarm.theftMark.day,
            openCrimes: owner.alarm.crimes.count,
            last: owner.lastAlarm.text,
            jail: owner.jailStay,
            jailFollowers: owner.jailFollowers
        )
        readout.trespass = CrimeAlarmReadout.Trespass(
            isTrespassing: owner.isPlayerTrespassing,
            isWarnedToLeave: owner.isPlayerWarnedToLeave,
            isCellOpened: owners.isCellOpened(at: world.currentCellLocation)
        )
        readout.arrest.enemies = owner.guards.enemySince.keys.sorted()
        readout.arrest.seeking = owner.guards.seeking.sorted()
        readout.arrest.surrenderedTo = owner.guards.surrenderedTo.sorted()
        readout.arrest.isBeingArrested = owner.isBeingArrested
        readout.arrest.hasEscapedJail = owner.hasEscapedJail
        return readout
    }
}
