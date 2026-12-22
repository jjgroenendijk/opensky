// What NPCs do with each other: random conversations (`ADIA`) and the walk to the
// partner, hellos in passing (`AHEL`), watching a fight, and finding a body (`DEAD`).
// Values in, values out; the coordinator runs the commands. Rules:
// docs/skyrim/dialogue/random-conversations.md.

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyQuestsInterface
import simd

/// One loaded actor as the social pass sees it.
nonisolated public struct SocialActor: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    /// The interrupt flags (`PKDT`) of the package it runs. Nil: no package.
    public let interruptFlags: UInt16?
    public let isDead: Bool
    public let isInScene: Bool
    public let isInCombat: Bool
    public let combatTarget: ReferenceKey?
    /// The body's heading in radians, 0 along +Y and growing toward +X.
    public var heading: Float = 0
    public var posture: SocialPosture = .standing
    /// It walks or runs now.
    public var isMoving = false
    /// It fights with a bow, a crossbow, a staff, or a spell.
    public var fightsRanged = false
    /// Its race has the size Extra Large, so it looks at actors from further away.
    public var isLargeCreature = false
    /// The place of the sandbox it runs. Nil: it runs no sandbox.
    public var talkPlace: SocialTalkPlace?

    public init(
        key: ReferenceKey, feet: SIMD3<Float>, interruptFlags: UInt16?,
        isDead: Bool = false, isInScene: Bool = false, isInCombat: Bool = false,
        combatTarget: ReferenceKey? = nil
    ) {
        self.key = key
        self.feet = feet
        self.interruptFlags = interruptFlags
        self.isDead = isDead
        self.isInScene = isInScene
        self.isInCombat = isInCombat
        self.combatTarget = combatTarget
    }

    /// `PKDT` interrupt flag 0x02: random conversations and hellos in passing.
    public static let conversationFlag: UInt16 = 0x02

    var allowsConversation: Bool {
        (interruptFlags ?? 0) & Self.conversationFlag != 0
    }

    /// `PKDT` interrupt flag 0x04: observe combat behaviour.
    var observesCombat: Bool {
        (interruptFlags ?? 0) & 0x04 != 0
    }

    /// `PKDT` interrupt flag 0x08: greet corpse behaviour.
    var greetsCorpses: Bool {
        (interruptFlags ?? 0) & 0x08 != 0
    }

    /// Alive, not the player, not in a scene, and not fighting.
    var isFree: Bool {
        !isDead && !isInScene && !isInCombat && combatTarget == nil && key != .player
    }
}

nonisolated public enum SocialPosture: Equatable, Sendable {
    case standing, sitting, sleeping
}

/// The world facts of one social pass.
nonisolated public struct SocialFrame: Sendable {
    public var actors: [SocialActor]
    /// Real seconds since the session started.
    public var now: Double
    public var isInterior: Bool
    /// The player is in the dialogue menu, which the CK counts as an important conversation.
    public var playerInConversation: Bool
    /// The player's feet. Nil: no player, and no actor is near enough to talk.
    public var player: SIMD3<Float>?
    /// Where a conversation partner with no loaded body stands, when the world knows.
    public var absentPartners: [ReferenceKey: SIMD3<Float>] = [:]
    /// The actors whose detection of the player is at level 1 or more. Nil when the world
    /// has no detection, so every looker counts as detecting the player.
    public var detectsPlayer: Set<ReferenceKey>?
    /// The actors whose last detection update found a line of sight to the player within
    /// detection range, whatever their facing. Nil when the world has no detection.
    public var seesPlayer: Set<ReferenceKey>?

    public init(
        actors: [SocialActor], now: Double, isInterior: Bool, playerInConversation: Bool,
        player: SIMD3<Float>?
    ) {
        self.actors = actors
        self.now = now
        self.isInterior = isInterior
        self.playerInConversation = playerInConversation
        self.player = player
    }
}

nonisolated public enum SocialEventCore {
    /// The commands this pass sends, in a fixed order: bodies, watchers, hellos,
    /// conversations, then the conversations already running.
    public static func pass(
        _ frame: SocialFrame,
        settings: SocialSettings,
        state: inout SocialState,
        canSee: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        var frame = frame
        frame.actors.sort { $0.key < $1.key }
        let elapsed = state.lastPass.map { max(0, frame.now - $0) } ?? 0
        state.lastPass = frame.now
        let reacts = frame.now >= state.nextReaction
        if reacts {
            state.nextReaction = frame.now + SocialLimits.reactionSeconds
        }
        var commands: [SocialEventCommand] = []
        if reacts {
            commands += bodies(frame, settings: settings, state: &state, canSee: canSee)
        }
        commands += finders(frame, state: &state)
        commands += spectators(
            frame, timing: WatchTiming(settings: settings, elapsed: elapsed, reacts: reacts),
            state: &state, canSee: canSee
        )
        if !frame.playerInConversation {
            commands += hellos(frame, settings: settings, state: &state, canSee: canSee)
            commands += conversations(frame, settings: settings, elapsed: elapsed, state: &state)
        }
        commands += progress(frame, settings: settings, state: &state, canSee: canSee)
        return commands
    }

    /// The default look target of each free actor near the player, checked and held by
    /// the look settings. A walker with flag 0x02 whose new target is an NPC sends `AHEL`.
    static func hellos(
        _ frame: SocialFrame, settings: SocialSettings = .documentedDefaults,
        state: inout SocialState,
        canSee: (SocialActor, SocialActor) -> Bool
    ) -> [SocialEventCommand] {
        guard let playerFeet = frame.player else { return [] }
        let player = SocialActor(key: .player, feet: playerFeet, interruptFlags: nil)
        var commands = dropUnseenPlayer(frame, settings: settings, state: &state)
        var checks = 0
        for looker in frame.actors where looker.isFree {
            guard
                checks < settings.lookChecksPerPass,
                withinLookGate(looker, of: playerFeet, settings: settings)
            else { continue }
            let last = state.looks[looker.key]
            guard frame.now >= (last?.nextCheck ?? -.infinity) else { continue }
            checks += 1
            let span = Double(settings.lookCheckMin) ... Double(settings.lookCheckMax)
            let unit = Double(state.random.next() % 1000) / 1000
            var look = SocialLook(
                nextCheck: frame.now + span.lowerBound + (span.upperBound - span.lowerBound) * unit,
                feet: looker.feet, checkedAt: frame.now
            )
            look.target = last?.target
            look.heldUntil = last?.heldUntil ?? -.infinity
            defer { state.looks[looker.key] = look }
            guard !state.isBusy(looker.key) else {
                if look.target != nil {
                    commands.append(.defaultLook(looker.key, at: nil))
                }
                look.target = nil
                continue
            }
            // A new pick waits until the hold is over, and no candidate keeps the old target.
            guard frame.now > look.heldUntil else { continue }
            let old = look.target
            let walks = last.map {
                isMoving(from: $0.feet, at: $0.checkedAt, to: looker.feet, now: frame.now)
            } ?? false
            let candidates = [player] + frame.actors
            let reach = looker.isLargeCreature
                ? settings.largeCreatureLookDistance : settings.lookDistance
            // A moving looker needs the line of sight to the player too.
            let target = candidates.first { candidate in
                guard
                    isLookTarget(candidate, of: looker, old: old, reach: reach),
                    detects(candidate, by: looker, frame: frame)
                else { return false }
                return candidate.key == .player && !walks || canSee(looker, candidate)
            }
            guard let target else { continue }
            look.target = target.key
            look.heldUntil = frame.now + Double(settings.lookHoldSeconds)
            if target.key != old {
                commands.append(.defaultLook(looker.key, at: target.key))
            }
            guard target.key != .player else { continue }
            if target.key != old, walks, looker.allowsConversation, !target.isInScene {
                commands.append(.reportStoryEvent(event("AHEL", looker.key, target.key)))
            }
        }
        return commands
    }

    /// The distance gate of the look update: only actors this near the player check.
    static func withinLookGate(
        _ looker: SocialActor, of playerFeet: SIMD3<Float>, settings: SocialSettings
    ) -> Bool {
        simd_distance(looker.feet, playerFeet) <= (looker.isLargeCreature
            ? settings.largeCreatureLookDistance : settings.lookPlayerDistance)
    }

    /// The player is picked only when the looker detects the player. OpenSky has no
    /// detection of one NPC by another, so an NPC candidate needs the line of sight alone.
    static func detects(
        _ candidate: SocialActor,
        by looker: SocialActor,
        frame: SocialFrame
    ) -> Bool {
        candidate.key != .player || frame.detectsPlayer?.contains(looker.key) ?? true
    }

    /// Each looker within the gate whose target is the player, and whose last detection
    /// update lost the line of sight to the player, lets the player go at once. The hold
    /// timer stays.
    static func dropUnseenPlayer(
        _ frame: SocialFrame, settings: SocialSettings, state: inout SocialState
    ) -> [SocialEventCommand] {
        guard let playerFeet = frame.player, let seeing = frame.seesPlayer else { return [] }
        var commands: [SocialEventCommand] = []
        for looker in frame.actors where state.looks[looker.key]?.target == .player {
            guard
                withinLookGate(looker, of: playerFeet, settings: settings),
                !seeing.contains(looker.key)
            else { continue }
            state.looks[looker.key]?.target = nil
            commands.append(.defaultLook(looker.key, at: nil))
        }
        return commands
    }

    /// The rules of docs/skyrim/animation/head-tracking.md#the-default-target, without detection.
    static func isLookTarget(
        _ target: SocialActor, of looker: SocialActor, old: ReferenceKey?,
        reach: Float = SocialSettings.documentedDefaults.lookDistance
    ) -> Bool {
        guard target.key != looker.key, !target.isDead else { return false }
        let offset = target.feet - looker.feet
        let distance = simd_length(offset)
        guard distance <= reach else { return false }
        if target.key != .player, distance < SocialLimits.lookNearDistance {
            return false
        }
        if looker.posture != .standing, target.posture != .standing {
            return false
        }
        guard target.key != old else { return true }
        let turn = (atan2(offset.x, offset.y) - looker.heading).remainder(dividingBy: 2 * .pi)
        return abs(turn) <= SocialLimits.lookHalfAngle
    }

    static func isMoving(
        from old: SIMD3<Float>, at then: Double, to feet: SIMD3<Float>, now: Double
    ) -> Bool {
        let seconds = Float(now - then)
        return seconds > 0 && simd_distance(old, feet) / seconds >= SocialLimits.movingSpeed
    }

    static func rollTimer(_ settings: SocialSettings, _ random: inout SplitMix64) -> Double {
        let span = Double(settings.timerMax - settings.timerMin)
        let unit = Double(random.next() % 1_000_000) / 1_000_000
        return Double(settings.timerMin) + span * unit
    }

    static func event(_ code: FourCC, _ first: ReferenceKey, _ second: ReferenceKey)
        -> StoryEventData
    {
        var event = StoryEventData(event: code)
        event.actor1 = first
        event.actor2 = second
        return event
    }
}
