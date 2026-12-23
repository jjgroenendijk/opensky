// Reactions to what an actor detects: a dead body (`DEAD`, a walk to it, and a
// `NoticeCorpse` line). docs/skyrim/dialogue/watching-and-bodies.md#finding-a-body-dead.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import simd

nonisolated extension SocialEventCore {
    /// A finder with flag 0x08 notices a body within 400 units that no actor checked in the
    /// last 20 s. An actor in a scene reacts too. It leaves its conversation and goes to the body.
    static func bodies(
        _ frame: SocialFrame, timing: WatchTiming,
        state: inout SocialState, notices: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        let now = frame.now
        let bodies = frame.actors.filter { $0.isDead && !$0.startsDead && !$0.hasAshPile }
        guard !bodies.isEmpty else { return [] }
        var commands: [SocialEventCommand] = []
        for finder in frame.actors
            where timing.reactors.contains(finder.key) && finder.greetsCorpses
            && state.finders[finder.key] == nil
        {
            let body = bodies.first { body in
                now - (state.bodyChecks[body.key] ?? -.infinity) >= SocialLimits.bodySeconds
                    && state.bodyIgnorers[body.key]?.contains(finder.key) != true
                    && simd_distance(finder.feet, body.feet) <= SocialLimits.bodyDistance
                    && notices(finder, body)
            }
            guard let body else { continue }
            state.bodyChecks[body.key] = now
            state.bodyIgnorers[body.key, default: []].insert(finder.key)
            commands += leaveConversation(
                finder.key, settings: timing.settings, state: &state
            )
            commands.append(.reportStoryEvent(event("DEAD", finder.key, body.key)))
            guard !finder.runsOwnBodyVisit else { continue }
            state.finders[finder.key] = SocialFinder(body: body.key, startedAt: now)
            if finder.posture != .standing {
                commands.append(.standUp(finder.key))
            }
            if simd_distance(finder.feet, body.feet) > SocialLimits.bodyArriveDistance {
                commands.append(.walk(finder.key, to: body.feet))
            }
        }
        return commands
    }

    /// Ends the walk of each finder that reached its body. It says its line, unless the body
    /// remembers it, and stays while it speaks. A finder that cannot reach it has no time limit.
    static func finders(_ frame: SocialFrame, state: inout SocialState) -> [SocialEventCommand] {
        guard !state.finders.isEmpty else { return [] }
        let byKey = Dictionary(frame.actors.map { ($0.key, $0) }) { first, _ in first }
        var commands: [SocialEventCommand] = []
        for (key, find) in state.finders.sorted(by: { $0.key < $1.key }) {
            guard
                let finder = byKey[key], let body = byKey[find.body],
                !finder.isDead, !finder.isInCombat
            else {
                commands += endFind(key, state: &state)
                continue
            }
            if let since = find.examinesSince {
                if frame.now > since, !frame.speakers.contains(key) {
                    commands += endFind(key, state: &state)
                }
                continue
            }
            guard simd_distance(finder.feet, body.feet) <= SocialLimits.bodyArriveDistance else {
                commands += walkOn(finder, to: body, now: frame.now, state: &state)
                continue
            }
            guard state.bodyKillers[find.body] != key else {
                commands += endFind(key, state: &state)
                continue
            }
            state.finders[key]?.examinesSince = frame.now
            commands.append(.halt(key))
            commands.append(.say("NOTI", key, lookAt: find.body))
        }
        return commands
    }

    /// A finder that stands still away from its body asks for a path again.
    private static func walkOn(
        _ finder: SocialActor, to body: SocialActor, now: Double, state: inout SocialState
    ) -> [SocialEventCommand] {
        guard
            let find = state.finders[finder.key], !finder.isMoving, !finder.isChangingSeat,
            finder.posture == .standing,
            now - find.walkAskedAt >= SocialLimits.finderPathSeconds
        else { return [] }
        state.finders[finder.key]?.walkAskedAt = now
        return [.walk(finder.key, to: body.feet)]
    }

    /// Its package goes on, or the fight it watched before the body.
    static func endFind(_ key: ReferenceKey, state: inout SocialState) -> [SocialEventCommand] {
        state.finders[key] = nil
        return [.stopWalking(key)] + (state.spectators[key] == nil ? [] : [.hold(key)])
    }

    /// Ends the conversation `actor` is in, if any.
    static func leaveConversation(
        _ actor: ReferenceKey, settings: SocialSettings, state: inout SocialState
    ) -> [SocialEventCommand] {
        guard let talk = state.conversation(of: actor) else { return [] }
        state.conversations.removeAll { $0 == talk }
        return end(talk, settings: settings, state: &state)
    }
}
