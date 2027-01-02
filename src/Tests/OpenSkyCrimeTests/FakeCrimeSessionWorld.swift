// A `CrimeSessionWorld` made of plain values, for `CrimeCoordinatorTests`.

@testable import OpenSkyCrime
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd

@MainActor
final class FakeCrimeSessionWorld: CrimeSessionWorld {
    var references: (any PapyrusWorldReferenceSource)?
    var currentCellLocation: CellSceneLocation?
    var cellOwners: [CellSceneLocation: RecordOwnership] = [:]
    var cellLinks: [CellSceneLocation: FormID] = [:]
    /// The `ECZN` each reference takes, written in the fixture plugin.
    var zoneLinks: [ReferenceKey: FormID] = [:]
    /// The `CELL` record each exterior place is loaded from.
    var cellRecords: [CellSceneLocation: FormID] = [:]
    /// The `ECZN` each cell names, written in the fixture plugin.
    var cellZones: [CellSceneLocation: FormID] = [:]
    /// The doors, activators, and furniture.
    var ownOwnerOnly: Set<ReferenceKey> = []
    var teammates: Set<ReferenceKey> = []
    var crosshairInteraction: PlacedInteraction?
    var hasFactionData = true
    var memberships: [ReferenceKey: ActorFactionState] = [:]
    var profiles: [ReferenceKey: ActorSocialProfile] = [:]
    var inventory: (any InventoryAccess)?
    var gameSeconds: Double?
    var hourOfDay: Float?
    var playerFeet: SIMD3<Float>?
    var observers: [CrimeObserver] = []
    private(set) var moved: [ReferenceKey: SIMD3<Float>] = [:]
    private(set) var stopped: [ReferenceKey] = []
    private(set) var suspended: Set<ReferenceKey> = []
    private(set) var resumed: [ReferenceKey] = []
    var isDialogueOpen = false
    /// What `beginDialogue` sets `isDialogueOpen` to.
    var dialogueOpens = false
    var lastDialogueOutcome: String?
    private(set) var spokenTo: [ReferenceKey] = []
    var trespassFlags: [CellSceneLocation: CellTrespassFlags] = [:]
    var living: [CrimeObserver] = []
    var dead: Set<ReferenceKey> = []
    /// Where `enterJail` puts the player; nil refuses the door.
    var jailCell: CellSceneLocation?
    var lockpick: FormID?
    private(set) var leftJail: [ReferenceKey] = []
    var followers: [ReferenceKey] = []
    private(set) var parked: [ReferenceKey: ReferenceKey] = [:]
    private(set) var released: [ReferenceKey] = []
    /// Each actor's distance to any marker; nil is another space.
    var markerDistances: [ReferenceKey: Float] = [:]
    private(set) var lostProgress: [Int] = []
    var fighting: Set<ReferenceKey> = []
    var reactions: [ReferenceKey: AlarmReactionTerms] = [:]
    var itemValues: [FormID: Int64] = [:]
    /// Each item given back, by the actor that took it.
    private(set) var givenBack: [ReferenceKey: [FormID]] = [:]

    var playerTargets: [ReferenceKey] = []

    func playerCombatTargets() -> [ReferenceKey] {
        playerTargets
    }

    func isInCombat(_ key: ReferenceKey) -> Bool {
        fighting.contains(key)
    }

    /// Guards a scene or a script holds.
    var held: Set<ReferenceKey> = []

    func canTakeCrime(_ key: ReferenceKey) -> Bool {
        !fighting.contains(key) && !held.contains(key)
    }

    func alarmReaction(of observer: ReferenceKey, toward _: ReferenceKey) -> AlarmReactionTerms? {
        reactions[observer]
    }

    func giveBack(_ item: FormID, count: Int32, to actor: ReferenceKey) -> Bool {
        givenBack[actor, default: []].append(contentsOf: Array(repeating: item, count: Int(count)))
        return true
    }

    func cellTrespassFlags(at location: CellSceneLocation) -> CellTrespassFlags {
        trespassFlags[location] ?? CellTrespassFlags()
    }

    func livingActors() -> [CrimeObserver] {
        living.filter { !dead.contains($0.key) }
    }

    func isDead(_ key: ReferenceKey) -> Bool {
        dead.contains(key)
    }

    var unconscious: Set<ReferenceKey> = []

    func isUnconscious(_ key: ReferenceKey) -> Bool {
        unconscious.contains(key)
    }

    var killMoves: Set<ReferenceKey> = []

    func isInKillMove(_ key: ReferenceKey) -> Bool {
        killMoves.contains(key)
    }

    func enterJail(through _: ReferenceKey) -> Bool {
        jailCell != nil
    }

    func playerFollowers() -> [ReferenceKey] {
        followers
    }

    func parkFollower(_ follower: ReferenceKey, at marker: ReferenceKey) -> Bool {
        parked[follower] = marker
        return true
    }

    func releaseFollower(_ follower: ReferenceKey) {
        released.append(follower)
    }

    func distance(of key: ReferenceKey, toMarker _: ReferenceKey) -> Float? {
        markerDistances[key]
    }

    var favourTerms: [ReferenceKey: CrimeFavourTerms] = [:]

    func crimeFavourTerms(of witness: ReferenceKey, target _: ReferenceKey?) -> CrimeFavourTerms? {
        favourTerms[witness]
    }

    func leaveJail(to marker: ReferenceKey) -> Bool {
        leftJail.append(marker)
        return true
    }

    func loseJailProgress(ofSkills count: Int) -> Int {
        lostProgress.append(count)
        return 3
    }

    var lockpickItem: FormID? {
        lockpick
    }

    var questItemSet: Set<FormID> = []

    var questItems: Set<FormID> {
        questItemSet
    }

    func cellOwnership(at location: CellSceneLocation) -> RecordOwnership? {
        cellOwners[location]
    }

    func cellLocationLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)? {
        cellLinks[location].map { ($0, CrimeFixture.pluginName) }
    }

    func encounterZoneLink(of key: ReferenceKey) -> (link: FormID, plugin: String)? {
        zoneLinks[key].map { ($0, CrimeFixture.pluginName) }
    }

    func cellRecord(at location: CellSceneLocation) -> FormID? {
        cellRecords[location]
    }

    func cellZoneLink(at location: CellSceneLocation) -> (link: FormID, plugin: String)? {
        cellZones[location].map { ($0, CrimeFixture.pluginName) }
    }

    func takesOnlyOwnOwner(_ key: ReferenceKey) -> Bool {
        ownOwnerOnly.contains(key)
    }

    var commanders: [ReferenceKey: ReferenceKey] = [:]

    func commander(of key: ReferenceKey) -> ReferenceKey? {
        commanders[key]
    }

    func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        teammates.contains(key)
    }

    var arrows: Set<FormID> = []

    func isAmmunition(_ item: FormID) -> Bool {
        arrows.contains(item)
    }

    func itemValue(of item: FormID) -> Int64 {
        itemValues[item] ?? 0
    }

    func actorName(_ key: ReferenceKey) -> String {
        "Actor \(key)"
    }

    func factionMemberships(of key: ReferenceKey) -> ActorFactionState? {
        hasFactionData ? memberships[key] ?? ActorFactionState() : nil
    }

    func socialProfile(of key: ReferenceKey) -> ActorSocialProfile? {
        profiles[key]
    }

    func reactionTerms(of _: ActorSocialProfile) -> ReactionTermsReadout? {
        nil
    }

    func joinFaction(_ faction: ReferenceKey, actor key: ReferenceKey, rank: Int8) -> Bool {
        let state = memberships[key] ?? ActorFactionState()
        memberships[key] = state.joining(faction, rank: rank)
        return memberships[key]?.memberships != state.memberships
    }

    func leaveFaction(_ faction: ReferenceKey, actor key: ReferenceKey) -> Bool {
        let state = memberships[key] ?? ActorFactionState()
        memberships[key] = state.leaving(faction)
        return memberships[key]?.memberships != state.memberships
    }

    func targetOwnership() -> ReferenceOwnershipReadout? {
        nil
    }

    func stolenPlayerStacks() -> [ItemStackReadout] {
        []
    }

    func vendor(faction _: ReferenceKey) -> Vendor? {
        nil
    }

    func vendor(of _: ReferenceKey) -> Vendor? {
        nil
    }

    func passGameTime(days: Int) {
        gameSeconds = (gameSeconds ?? 0) + Double(days) * 86400
    }

    func movePlayer(toMarker _: ReferenceKey) -> Bool {
        false
    }

    func actorsDetectingPlayer() -> [CrimeObserver] {
        observers
    }

    func moveActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> String? {
        moved[key] = point
        return "moving"
    }

    var attackedOnSight: Set<ReferenceKey> = []

    func isAttackedOnSight(_ key: ReferenceKey) -> Bool {
        attackedOnSight.contains(key)
    }

    private(set) var flights: [(criminal: ReferenceKey, threat: ReferenceKey)] = []

    func startFlight(of criminal: ReferenceKey, from threat: ReferenceKey) {
        flights.append((criminal, threat))
    }

    func stopActor(_ key: ReferenceKey) {
        stopped.append(key)
    }

    func suspendPackage(for key: ReferenceKey) {
        suspended.insert(key)
    }

    func resumePackage(for key: ReferenceKey) {
        resumed.append(key)
    }

    func beginDialogue(with speaker: ReferenceKey) {
        spokenTo.append(speaker)
        isDialogueOpen = dialogueOpens
    }
}

/// Places every reference in one cell and decodes only the entries a test adds.
final class FakeCrimeReferences: PapyrusWorldReferenceSource {
    let cell: CellSceneLocation
    var entries: [RuntimeReferenceEntry] = []
    /// The plugin placements of references that are not loaded.
    var placements: [ReferenceKey: PluginPlacement] = [:]

    init(cell: CellSceneLocation) {
        self.cell = cell
    }

    func referenceEntry(formID: FormID) -> RuntimeReferenceEntry? {
        entries.first { $0.formID == formID }
    }

    func referenceEntry(key: ReferenceKey) -> RuntimeReferenceEntry? {
        entries.first { $0.key == key }
    }

    func residentEntries() -> [RuntimeReferenceEntry] {
        entries
    }

    func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
        cell
    }

    func pluginPlacement(of key: ReferenceKey) -> PluginPlacement? {
        placements[key]
    }

    func activateChildren(of _: ReferenceKey) -> [ActivateChild] {
        []
    }
}
