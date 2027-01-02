// The world side of the crime domain: what `CrimeCoordinator` reads from and
// asks of the running session. The app answers it; a test passes a fake.
// See docs/opensky/core/coordinators.md.

public import OpenSkyCrimeInterface
public import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyWorldInterface
import simd

/// What `CrimeCoordinator` reads from and asks of the running world.
@MainActor
public protocol CrimeSessionWorld: AnyObject {
    // MARK: - Places and references

    /// Nil without a streamed world.
    var references: (any PapyrusWorldReferenceSource)? { get }
    var currentCellLocation: CellSceneLocation? { get }
    /// The `XOWN` of a resident cell.
    func cellOwnership(at location: CellSceneLocation) -> RecordOwnership?
    /// The Public Area and Off Limits flags of a resident cell.
    func cellTrespassFlags(at location: CellSceneLocation) -> CellTrespassFlags
    /// The `CELL` record of a resident cell, inside or outside.
    func cellRecord(at location: CellSceneLocation) -> FormID?
    /// The `ECZN` link of a resident cell, else outside its worldspace's, with its plugin.
    func cellZoneLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)?
    /// Whether `key` is a door, an activator, or furniture.
    func takesOnlyOwnOwner(_ key: ReferenceKey) -> Bool
    /// The `XLCN` of a resident cell, with the plugin that placed the cell.
    func cellLocationLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)?
    /// Zero for a form no loaded plugin describes.
    func itemValue(of item: FormID) -> Int64
    func isAmmunition(_ item: FormID) -> Bool
    func actorName(_ key: ReferenceKey) -> String
    var crosshairInteraction: PlacedInteraction? { get }

    // MARK: - Factions

    /// False without faction data.
    var hasFactionData: Bool { get }
    /// Seeded first. Nil without faction data.
    func factionMemberships(of key: ReferenceKey) -> ActorFactionState?
    /// Seeded first. Nil without faction data or for an actor not resident.
    func socialProfile(of key: ReferenceKey) -> ActorSocialProfile?
    /// Every term of what `observer` makes of the player.
    func reactionTerms(of observer: ActorSocialProfile) -> ReactionTermsReadout?
    /// - Returns: true when the stored memberships changed.
    func joinFaction(_ faction: ReferenceKey, actor key: ReferenceKey, rank: Int8) -> Bool
    /// - Returns: true when the actor was a member.
    func leaveFaction(_ faction: ReferenceKey, actor key: ReferenceKey) -> Bool

    // MARK: - Items and vendors

    /// Nil without an item runtime.
    var inventory: (any InventoryAccess)? { get }
    func targetOwnership() -> ReferenceOwnershipReadout?
    func stolenPlayerStacks() -> [ItemStackReadout]
    func vendor(faction key: ReferenceKey) -> Vendor?
    func vendor(of actor: ReferenceKey) -> Vendor?

    // MARK: - Clock and player

    /// `GameClock.totalGameSeconds`. Nil when no world is running.
    var gameSeconds: Double? { get }
    var hourOfDay: Float? { get }
    func passGameTime(days: Int)
    var playerFeet: SIMD3<Float>? { get }
    /// Puts the player on a resident marker. False when it is not resident.
    func movePlayer(toMarker marker: ReferenceKey) -> Bool

    // MARK: - Jail

    /// Goes through the faction's `JAIL` PrisonMarker door into the cell. False when
    /// the door has no `XTEL` or a transition is already running.
    func enterJail(through marker: ReferenceKey) -> Bool
    /// Goes back out through the cell's PrisonMarker door, whose `XTEL` leads to `marker`.
    func leaveJail(to marker: ReferenceKey) -> Bool
    /// Gives and wears the `JOUT` pieces. Returns the pieces given.
    func wearJailOutfit(_ outfit: FormID) -> [FormID]
    /// Clears the progress of up to `count` skills, the least progress first. Returns how
    /// many lost progress.
    func loseJailProgress(ofSkills count: Int) -> Int
    /// The one item an inmate keeps, the lockpick. Nil without lock data.
    var lockpickItem: FormID? { get }
    /// The bases a quest alias marks as quest items, which never leave the player.
    var questItems: Set<FormID> { get }

    // MARK: - Guards

    /// Every living resident actor that detects the player. Empty without a
    /// perception pass.
    func actorsDetectingPlayer() -> [CrimeObserver]
    /// Every living resident actor, where it stands.
    func livingActors() -> [CrimeObserver]
    func isDead(_ key: ReferenceKey) -> Bool
    func isUnconscious(_ key: ReferenceKey) -> Bool
    /// Nil without a streamed world.
    func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> String?
    func stopActor(_ key: ReferenceKey)
    /// `criminal` flees from `threat`, unless it fights.
    func startFlight(of criminal: ReferenceKey, from threat: ReferenceKey)
    func suspendPackage(for key: ReferenceKey)
    func resumePackage(for key: ReferenceKey)
    var isDialogueOpen: Bool { get }
    var lastDialogueOutcome: String? { get }
    func beginDialogue(with speaker: ReferenceKey)

    /// The `ECZN` link that answers for `key`, and the plugin it is written in: the
    /// reference's own `XEZN`, else its cell's, else its worldspace's. Nil for an actor.
    func encounterZoneLink(of key: ReferenceKey) -> (link: FormID, plugin: String)?

    /// Whether `key` fights anyone now. An actor in combat does not hear an alarm.
    func isInCombat(_ key: ReferenceKey) -> Bool
    /// The actors on the list of targets of the player's combat group.
    func playerCombatTargets() -> [ReferenceKey]
    /// Whether a guard is free to take a crime: not in combat, not unconscious or
    /// restrained, and in no scene that may not be interrupted.
    func canTakeCrime(_ key: ReferenceKey) -> Bool
    /// What the alarm's hostility test reads of `observer` toward `target`.
    func alarmReaction(of observer: ReferenceKey, toward target: ReferenceKey)
        -> AlarmReactionTerms?
    /// Moves up to `count` of `item` from the player to `actor`, no longer stolen.
    func giveBack(_ item: FormID, count: Int32, to actor: ReferenceKey) -> Bool

    /// Whether `key` carries the mark of `SetAttackActorOnSight`.
    func isAttackedOnSight(_ key: ReferenceKey) -> Bool
    func isInKillMove(_ key: ReferenceKey) -> Bool
    /// Whether `key` carries the teammate mark of `SetPlayerTeammate`.
    func isPlayerTeammate(_ key: ReferenceKey) -> Bool
    /// Who commands `key`, such as the caster that raised it. Nil for a free actor.
    func commander(of key: ReferenceKey) -> ReferenceKey?
    /// The followers with the player now: living teammates whose package runs.
    func playerFollowers() -> [ReferenceKey]
    /// Stands `follower` at the door `marker` and holds it there. False when it cannot.
    func parkFollower(_ follower: ReferenceKey, at marker: ReferenceKey) -> Bool
    /// Lets a parked follower's package run again, so it follows the player.
    func releaseFollower(_ follower: ReferenceKey)
    /// Nil when the two do not stand in the same space.
    func distance(of key: ReferenceKey, toMarker marker: ReferenceKey) -> Float?
    /// What the favour test reads of `witness`, the player, and `target`. Nil when the
    /// witness is not a resident actor.
    func crimeFavourTerms(of witness: ReferenceKey, target: ReferenceKey?) -> CrimeFavourTerms?
}

extension CrimeSessionWorld {
    public func cellTrespassFlags(at _: CellSceneLocation) -> CellTrespassFlags {
        CellTrespassFlags()
    }

    public func livingActors() -> [CrimeObserver] {
        []
    }

    public func isDead(_: ReferenceKey) -> Bool {
        false
    }

    public func enterJail(through _: ReferenceKey) -> Bool {
        false
    }

    public func leaveJail(to _: ReferenceKey) -> Bool {
        false
    }

    public func wearJailOutfit(_: FormID) -> [FormID] {
        []
    }

    public var lockpickItem: FormID? {
        nil
    }
}

/// One actor that sees the player, and where it stands.
nonisolated public struct CrimeObserver: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>

    public init(key: ReferenceKey, feet: SIMD3<Float>) {
        self.key = key
        self.feet = feet
    }
}

/// The two parts of a reaction the alarm's hostility test reads: the relationship rank's,
/// and the factions'.
nonisolated public struct AlarmReactionTerms: Equatable, Sendable {
    public let relationship: ActorReaction?
    public let faction: ActorReaction?

    public init(relationship: ActorReaction?, faction: ActorReaction?) {
        self.relationship = relationship
        self.faction = faction
    }
}
