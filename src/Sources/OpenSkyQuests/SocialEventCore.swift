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
    /// Its body is an ash pile now, which nobody finds as a corpse.
    public var hasAshPile = false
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
    /// What it sits on after `Actor.SetVehicle`.
    public var vehicle: ReferenceKey?
    /// The horse it rides.
    public var mount: ReferenceKey?
    /// The place of the sandbox it runs. Nil: it runs no sandbox.
    public var talkPlace: SocialTalkPlace?
    /// Part way into or out of a seat or a bed.
    public var isChangingSeat = false
    /// It runs a package of its base's own list for watching a fight.
    public var runsOwnWatch = false
    /// It runs a package of its base's own list for finding a body.
    public var runsOwnBodyVisit = false
    /// Its reference was placed as a dead body.
    public var startsDead = false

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
        (interruptFlags ?? 0) & Package.watchesFightsFlag != 0
    }

    /// `PKDT` interrupt flag 0x08: greet corpse behaviour.
    var greetsCorpses: Bool {
        (interruptFlags ?? 0) & Package.greetsCorpsesFlag != 0
    }

    /// Alive, not the player, and not fighting, so it may pick a default look target.
    var mayLook: Bool {
        !isDead && !isInCombat && combatTarget == nil && key != .player
    }

    /// `mayLook`, and not in a scene.
    var isFree: Bool {
        mayLook && !isInScene
    }
}

nonisolated public enum SocialPosture: Equatable, Sendable {
    case standing, sitting, sleeping
}

/// The look slots of one actor, which the default look reads.
nonisolated public struct SocialLookSlots: Equatable, Sendable {
    /// The default target the head holds now.
    public var target: ReferenceKey?
    /// No other slot than the script's is in use, and no hold runs.
    public var picks: Bool
    /// Its talk with the player ended since the last pass.
    public var endedTalk: Bool

    public init(target: ReferenceKey? = nil, picks: Bool = true, endedTalk: Bool = false) {
        self.target = target
        self.picks = picks
        self.endedTalk = endedTalk
    }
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
    /// The actors that speak a line now.
    public var speakers: Set<ReferenceKey> = []
    /// The actors whose dialogue countdown with the player runs.
    public var talksWithPlayer: Set<ReferenceKey> = []
    /// The look slots of each actor. Nil when the world has no head tracking.
    public var lookSlots: [ReferenceKey: SocialLookSlots]?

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
    /// The commands this pass sends, in a fixed order: watchers, bodies, hellos,
    /// conversations, then the conversations already running. `notices` says whether the first
    /// actor's detection of the second is at level 0 or more.
    public static func pass(
        _ frame: SocialFrame,
        settings: SocialSettings,
        state: inout SocialState,
        canSee: (SocialActor, SocialActor) -> Bool,
        detects: (SocialActor, SocialActor) -> Bool = { _, _ in true },
        notices: (SocialActor, SocialActor) -> Bool = { _, _ in true }
    ) -> [SocialEventCommand] {
        var frame = frame
        frame.actors.sort { $0.key < $1.key }
        let elapsed = state.lastPass.map { max(0, frame.now - $0) } ?? 0
        state.lastPass = frame.now
        noteResidents(frame, settings: settings, state: &state)
        let timing = WatchTiming(
            settings: settings, elapsed: elapsed, reactors: takeReactors(frame, state: &state)
        )
        var commands = spectators(
            frame, timing: timing,
            state: &state, notices: notices
        )
        commands += bodies(
            frame, timing: timing, state: &state, notices: notices
        )
        commands += finders(frame, state: &state)
        if !frame.playerInConversation {
            commands += hellos(
                frame, settings: settings, state: &state, canSee: canSee, detects: detects
            )
            commands += conversations(frame, settings: settings, elapsed: elapsed, state: &state)
        }
        commands += progress(frame, settings: settings, state: &state, canSee: canSee)
        return commands
    }

    /// The default look target of each actor near the player, checked and held by the look
    /// settings. A free walker with flag 0x02 whose new target is an NPC sends `AHEL`.
    static func hellos(
        _ frame: SocialFrame, settings: SocialSettings = .documentedDefaults,
        state: inout SocialState,
        canSee: (SocialActor, SocialActor) -> Bool,
        detects: (SocialActor, SocialActor) -> Bool = { _, _ in true }
    ) -> [SocialEventCommand] {
        guard let playerFeet = frame.player else { return [] }
        takeSlots(frame, state: &state)
        let player = SocialActor(key: .player, feet: playerFeet, interruptFlags: nil)
        var commands = dropUnseenPlayer(frame, settings: settings, state: &state)
        var checks = 0
        for looker in frame.actors where looker.mayLook {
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
            guard frame.lookSlots?[looker.key]?.picks ?? !state.isBusy(looker.key) else { continue }
            // A new pick waits until the hold is over, and no candidate keeps the old target.
            guard frame.now > look.heldUntil else { continue }
            let old = look.target
            let walks = last.map {
                isMoving(from: $0.feet, at: $0.checkedAt, to: looker.feet, now: frame.now)
            } ?? false
            let candidates = [player] + frame.actors
            let reach = settings.lookReach(isLargeCreature: looker.isLargeCreature)
            // Only a moving looker needs the line of sight.
            let target = candidates.first { candidate in
                guard
                    isLookTarget(candidate, of: looker, old: old, reach: reach),
                    candidate.vehicle != nil || looker.vehicle != nil
                    || (candidate.key == .player
                        ? frame.detectsPlayer?.contains(looker.key) ?? true
                        : detects(looker, candidate))
                else { return false }
                return !walks || canSee(looker, candidate)
            }
            guard let target else { continue }
            look.target = target.key
            look.heldUntil = frame.now + Double(settings.lookHoldSeconds)
            if target.key != old {
                commands.append(.defaultLook(looker.key, at: target.key))
            }
            guard target.key != .player else { continue }
            if
                target.key != old, walks, looker.isFree, looker.allowsConversation,
                !target.isInScene
            {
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

    /// The end of a talk with the player sets the check timer to 1 s, and the default target
    /// is the one the head holds.
    private static func takeSlots(_ frame: SocialFrame, state: inout SocialState) {
        guard let slots = frame.lookSlots else { return }
        for actor in frame.actors {
            guard let slot = slots[actor.key] else { continue }
            if slot.endedTalk {
                state.looks[actor.key, default: SocialLook(
                    nextCheck: 0, feet: actor.feet, checkedAt: frame.now
                )].nextCheck = frame.now + SocialLimits.lookAfterTalkSeconds
            }
            state.looks[actor.key]?.target = slot.target
        }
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
    /// A vehicle on either side skips every test but the distance.
    static func isLookTarget(
        _ target: SocialActor, of looker: SocialActor, old: ReferenceKey?,
        reach: Float = SocialSettings.documentedDefaults.lookDistance
    ) -> Bool {
        guard target.key != looker.key, !target.isDead else { return false }
        let offset = target.feet - looker.feet
        let distance = simd_length(offset)
        guard
            distance <= reach, target.key != looker.mount, target.mount != looker.key,
            target.key != looker.vehicle, target.vehicle != looker.key
        else { return false }
        if looker.vehicle != nil || target.vehicle != nil {
            return true
        }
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
