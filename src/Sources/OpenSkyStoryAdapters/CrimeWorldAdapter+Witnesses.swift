import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyCrime
import OpenSkyCrimeInterface
import OpenSkyDialogue
public import OpenSkyFactionsInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Witnesses that forward to the narrow parts of `CrimeWorldAdapter`.
extension CrimeWorldAdapter {
    public var hasFactionData: Bool {
        factions.hasFactionData
    }

    public func factionMemberships(of key: ReferenceKey) -> ActorFactionState? {
        factions.factionMemberships(of: key)
    }

    public func socialProfile(of key: ReferenceKey) -> ActorSocialProfile? {
        factions.socialProfile(of: key)
    }

    public func reactionTerms(of observer: ActorSocialProfile) -> ReactionTermsReadout? {
        factions.reactionTerms(of: observer)
    }

    public func joinFaction(_ faction: ReferenceKey, actor key: ReferenceKey, rank: Int8) -> Bool {
        factions.joinFaction(faction, actor: key, rank: rank)
    }

    public func leaveFaction(_ faction: ReferenceKey, actor key: ReferenceKey) -> Bool {
        factions.leaveFaction(faction, actor: key)
    }

    public var gameSeconds: Double? {
        jail.gameSeconds
    }

    public var hourOfDay: Float? {
        jail.hourOfDay
    }

    public func passGameTime(days: Int) {
        jail.passGameTime(days: days)
    }

    public var playerFeet: SIMD3<Float>? {
        jail.playerFeet
    }

    public func enterJail(through marker: ReferenceKey) -> Bool {
        jail.enterJail(through: marker)
    }

    public func leaveJail(to marker: ReferenceKey) -> Bool {
        jail.leaveJail(to: marker)
    }

    public func wearJailOutfit(_ outfit: FormID) -> [FormID] {
        jail.wearJailOutfit(outfit)
    }

    public func loseJailProgress(ofSkills count: Int) -> Int {
        jail.loseJailProgress(ofSkills: count)
    }

    public var lockpickItem: FormID? {
        jail.lockpickItem
    }

    public var questItems: Set<FormID> {
        jail.questItems
    }

    public func movePlayer(toMarker marker: ReferenceKey) -> Bool {
        jail.movePlayer(toMarker: marker)
    }

    public func actorsDetectingPlayer() -> [CrimeObserver] {
        actors.actorsDetectingPlayer()
    }

    public func livingActors() -> [CrimeObserver] {
        actors.livingActors()
    }

    public func isDead(_ key: ReferenceKey) -> Bool {
        actors.isDead(key)
    }

    public func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> String? {
        actors.moveActor(key, to: point)
    }

    public func stopActor(_ key: ReferenceKey) {
        actors.stopActor(key)
    }

    public func startFlight(of criminal: ReferenceKey, from threat: ReferenceKey) {
        actors.startFlight(of: criminal, from: threat)
    }

    public func isInCombat(_ key: ReferenceKey) -> Bool {
        actors.isInCombat(key)
    }

    public func isInKillMove(_ key: ReferenceKey) -> Bool {
        hosts.combat.isInKillMove(key)
    }

    public func playerCombatTargets() -> [ReferenceKey] {
        actors.playerCombatTargets()
    }

    public func canTakeCrime(_ key: ReferenceKey) -> Bool {
        actors.canTakeCrime(key)
    }

    public func alarmReaction(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> AlarmReactionTerms? {
        AlarmReads(owner: self).alarmReaction(of: observer, toward: target)
    }

    public func playerFollowers() -> [ReferenceKey] {
        actors.playerFollowers()
    }

    public func parkFollower(_ follower: ReferenceKey, at marker: ReferenceKey) -> Bool {
        actors.parkFollower(follower, at: marker)
    }

    public func releaseFollower(_ follower: ReferenceKey) {
        actors.releaseFollower(follower)
    }

    public func distance(of key: ReferenceKey, toMarker marker: ReferenceKey) -> Float? {
        actors.distance(of: key, toMarker: marker)
    }

    public func suspendPackage(for key: ReferenceKey) {
        actors.suspendPackage(for: key)
    }

    public func resumePackage(for key: ReferenceKey) {
        actors.resumePackage(for: key)
    }

    public var isDialogueOpen: Bool {
        actors.isDialogueOpen
    }

    public var lastDialogueOutcome: String? {
        actors.lastDialogueOutcome
    }

    public func beginDialogue(with speaker: ReferenceKey) {
        actors.beginDialogue(with: speaker)
    }
}

extension CrimeWorldAdapter {
    /// Reads how an actor reacts to a crime.
    struct AlarmReads {
        let owner: CrimeWorldAdapter

        func alarmReaction(
            of observer: ReferenceKey, toward target: ReferenceKey
        ) -> AlarmReactionTerms? {
            owner.factions.alarmReaction(of: observer, toward: target)
        }
    }
}
