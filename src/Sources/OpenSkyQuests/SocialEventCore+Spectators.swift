// Watching a fight: the threat list, the fight area, the comments, and the back-off.
// docs/skyrim/dialogue/watching-and-bodies.md#what-a-watcher-does.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import simd

/// The box around every known attacker and target, each widened by its threat distance.
nonisolated struct SocialFightArea: Equatable {
    let centre: SIMD3<Float>
    let radius: Float

    init?(_ threats: [SocialThreat], actors: [ReferenceKey: SocialActor]) {
        var members: [(feet: SIMD3<Float>, reach: Float)] = []
        for threat in threats {
            guard let attacker = actors[threat.attacker] else { continue }
            let reach = attacker.fightsRanged
                ? SocialLimits.rangedThreatDistance : SocialLimits.meleeThreatDistance
            members.append((attacker.feet, reach))
            if let target = threat.target.flatMap({ actors[$0] }) {
                let own = target.fightsRanged && target.isInCombat
                    ? SocialLimits.rangedThreatDistance : reach
                members.append((target.feet, own))
            }
        }
        guard let first = members.first else { return nil }
        var low = first.feet - SIMD3(repeating: first.reach)
        var high = first.feet + SIMD3(repeating: first.reach)
        for member in members.dropFirst() {
            low = simd_min(low, member.feet - SIMD3(repeating: member.reach))
            high = simd_max(high, member.feet + SIMD3(repeating: member.reach))
        }
        let centre = (low + high) / 2
        self.centre = centre
        radius = members.map { simd_distance($0.feet, centre) + $0.reach }.max() ?? 0
    }
}

nonisolated extension SocialEventCore {
    /// What every watch in one pass reads.
    struct WatchPass {
        let byKey: [ReferenceKey: SocialActor]
        let fighters: [SocialActor]
        let now: Double
        let elapsed: Double
        let reactors: Set<ReferenceKey>
        let speakers: Set<ReferenceKey>
        let settings: SocialSettings
    }

    /// The settings and the clock of one pass over the watches and the bodies.
    struct WatchTiming {
        let settings: SocialSettings
        let elapsed: Double
        /// The actors whose own detection pass runs now.
        let reactors: Set<ReferenceKey>
    }

    /// Starts, keeps, and ends each watch, and rolls the comments.
    static func spectators(
        _ frame: SocialFrame, timing: WatchTiming,
        state: inout SocialState, notices: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        let settings = timing.settings
        let actors = frame.actors
        let fighters = actors.filter { $0.key != .player && !$0.isDead && $0.isInCombat }
        guard !fighters.isEmpty || !state.spectators.isEmpty else { return [] }
        let pass = WatchPass(
            byKey: Dictionary(actors.map { ($0.key, $0) }) { first, _ in first },
            fighters: fighters, now: frame.now, elapsed: timing.elapsed,
            reactors: timing.reactors, speakers: frame.speakers, settings: settings
        )
        var commands: [SocialEventCommand] = []
        for (key, watch) in state.spectators.sorted(by: { $0.key < $1.key }) {
            commands += keepWatching((key, watch), pass: pass, state: &state, notices: notices)
        }
        for watcher in actors
            where timing.reactors.contains(watcher.key) && watcher.observesCombat
            && watcher.ownReaction != .spectator && state.spectators[watcher.key] == nil
        {
            let threats = detected(by: watcher, pass: pass, notices: notices)
            guard
                let area = SocialFightArea(threats, actors: pass.byKey),
                simd_distance(watcher.feet, area.centre) < SocialLimits.watchDistance
            else { continue }
            // A fight ends the walk to a body at once.
            if state.finders[watcher.key] != nil {
                commands += endFind(watcher.key, state: &state)
            }
            state.spectators[watcher.key] = SocialSpectator(threats: threats, startedAt: frame.now)
            commands += leaveConversation(watcher.key, settings: settings, state: &state)
            if watcher.posture != .standing {
                commands.append(.standUp(watcher.key))
            }
            commands += [.hold(watcher.key), .look(watcher.key, at: threats[0].attacker)]
        }
        return commands
    }

    /// The fighters the watcher detects now that do not fight the watcher.
    private static func detected(
        by watcher: SocialActor, pass: WatchPass, notices: (SocialActor, SocialActor) -> Bool
    ) -> [SocialThreat] {
        pass.fighters.filter { fighter in
            fighter.combatTarget != watcher.key
                && simd_distance(fighter.feet, watcher.feet) <= SocialLimits.watchDistance
                && notices(watcher, fighter)
        }.map { SocialThreat(attacker: $0.key, target: $0.combatTarget, lastSeen: pass.now) }
    }

    private static func keepWatching(
        _ entry: (key: ReferenceKey, watch: SocialSpectator), pass: WatchPass,
        state: inout SocialState, notices: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        let key = entry.key
        var watch = entry.watch
        guard let watcher = pass.byKey[key], !watcher.isDead, !watcher.isInCombat else {
            return stopWatching(key, watch, state: &state)
        }
        refreshThreats(&watch, watcher: watcher, pass: pass, notices: notices)
        guard
            let area = SocialFightArea(watch.threats, actors: pass.byKey),
            simd_distance(watcher.feet, area.centre) < SocialLimits.watchDistance
        else { return stopWatching(key, watch, state: &state) }
        var commands: [SocialEventCommand] = []
        let attacker = watch.threats[0].attacker
        watch.commentTimer -= pass.elapsed
        if
            watch.commentTimer <= 0, !pass.speakers.contains(key),
            Float(state.random.next() % UInt64(10000)) / Float(100)
            < pass.settings.observeCombatChance
        {
            watch.commentTimer = SocialLimits.commentSeconds
            commands.append(.say("OBCO", key, lookAt: attacker))
        }
        // The step to a body lies over the watch.
        if state.finders[key] == nil {
            commands += step(&watch, watcher: watcher, area: area, now: pass.now)
        }
        state.spectators[key] = watch
        return commands
    }

    /// A detected attacker is refreshed every 2 s, a new one joins on the watcher's next pass,
    /// and one not refreshed for `fAISpectatorRememberThreatTimer` is dropped.
    private static func refreshThreats(
        _ watch: inout SocialSpectator, watcher: SocialActor, pass: WatchPass,
        notices: (SocialActor, SocialActor) -> Bool
    ) {
        for index in watch.threats.indices {
            let threat = watch.threats[index]
            guard
                pass.now - threat.lastSeen >= SocialLimits.threatRefreshSeconds,
                let fighter = pass.byKey[threat.attacker],
                !fighter.isDead, fighter.isInCombat, fighter.combatTarget != watcher.key,
                notices(watcher, fighter)
            else { continue }
            watch.threats[index].lastSeen = pass.now
            watch.threats[index].target = fighter.combatTarget
        }
        if pass.reactors.contains(watcher.key) {
            let known = Set(watch.threats.map(\.attacker))
            watch.threats += detected(by: watcher, pass: pass, notices: notices)
                .filter { !known.contains($0.attacker) }
        }
        let remember = Double(pass.settings.spectatorRememberSeconds)
        watch.threats.removeAll { pass.now - $0.lastSeen > remember }
    }

    /// Every 1.5 s: look at the first attacker, and a still watcher inside the fight
    /// radius backs off to 128 units outside it, then faces the centre.
    private static func step(
        _ watch: inout SocialSpectator, watcher: SocialActor, area: SocialFightArea, now: Double
    ) -> [SocialEventCommand] {
        var commands: [SocialEventCommand] = []
        if watch.facesCentre {
            commands.append(.face(watcher.key, toward: area.centre))
        }
        guard now - watch.lastStep >= SocialLimits.watchStepSeconds else { return commands }
        let moved = watch.lastStepFeet.map {
            isMoving(from: $0, at: watch.lastStep, to: watcher.feet, now: now)
        } ?? false
        watch.lastStep = now
        watch.lastStepFeet = watcher.feet
        commands.append(.look(watcher.key, at: watch.threats[0].attacker))
        guard !moved else { return commands }
        if watch.backOffGoal != nil {
            watch.backOffGoal = nil
            watch.facesCentre = true
            commands += [.stopWalking(watcher.key), .hold(watcher.key)]
        }
        var away = watcher.feet - area.centre
        away.z = 0
        let distance = simd_length(away)
        guard distance < area.radius else { return commands }
        let direction = distance > 0 ? away / distance : SIMD3<Float>(1, 0, 0)
        var goal = area.centre + direction * (area.radius + SocialLimits.watchBackOff)
        goal.z = watcher.feet.z
        watch.backOffGoal = goal
        watch.facesCentre = false
        commands += [.sheathe(watcher.key), .backOff(watcher.key, to: goal)]
        return commands
    }

    private static func stopWatching(
        _ key: ReferenceKey, _ watch: SocialSpectator, state: inout SocialState
    ) -> [SocialEventCommand] {
        state.spectators[key] = nil
        guard state.finders[key] == nil else { return [] }
        let walk: [SocialEventCommand] = watch.backOffGoal == nil ? [] : [.stopWalking(key)]
        return walk + [.release(key), .look(key, at: nil)]
    }
}
