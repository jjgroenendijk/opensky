public import OpenSkyConditions
public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What the world adapters use of `CrimeCoordinator`.
public protocol CrimePort: CrimeArrestSession, CrimeScriptAlarms {
    associatedtype CrimeReporter: CrimeReporterPort
    func clearPrison()
    /// A script stopped the combat of `key`, which ends its anger at the player.
    func endAlert(of key: ReferenceKey)
    /// A script stopped the fight of `witness`, which drops every crime it knows.
    func forgetSeenCrimes(by witness: ReferenceKey)
    /// The player yields to `guards`. False when no faction of theirs seeks the arrest.
    func surrender(to guards: [ReferenceKey]) -> Bool
    /// The player draws its weapons, which ends a surrender.
    func resumeResistance()
    /// Whether the player committed a crime against `key` in the last 10 seconds.
    func isRecentVictim(_ key: ReferenceKey) -> Bool
    /// Deletes the player's crimes of the last 10 seconds against `members`. Gold stays.
    func forgiveCrimes(against members: [ReferenceKey])
    /// `StopCombatAlarm` on the player: whoever knows its crimes drops them.
    func markBeingArrested()
    var hasEscapedJail: Bool { get }
    /// Whether a crime made `key` angry with the player.
    func isAngry(_ key: ReferenceKey) -> Bool
    /// Papyrus `Game.SetPlayerReportCrime`: whether anybody reports what the player does.
    var reportsPlayerCrimes: Bool { get }
    /// Whether the crime faction of `victim` is that of `witness`, or in its shared crime list.
    func cares(_ witness: ReferenceKey, aboutCrimeAgainst victim: ReferenceKey) -> Bool
    /// `witness` fights and searches for the player because of a blow on `victim`. It can
    /// still charge the blow to its own crime faction.
    func chargeLaterAssault(on victim: ReferenceKey, by witness: ReferenceKey)
    /// Whether the attack is known already as the one that began a fight.
    func hasReportedAttack(on victim: ReferenceKey, by attacker: ReferenceKey) -> Bool
    /// A script reset `victim`: the crimes against it and its anger go. Bounties stay.
    func forgetCrimes(against victim: ReferenceKey)
    func conditionResolution() -> CrimeConditionResolution
    func crimeActor(_ key: ReferenceKey) -> CrimeActor
    func crimeOwner(of key: ReferenceKey) -> ReferenceOwner?
    /// Whether the cell `key` stands in is a public area or has an owner.
    func isPublicOrOwned(cellOf key: ReferenceKey) -> Bool
    /// Whether `key` counts as the owner of the interior `cell` or as the owner's friend.
    /// Its lock list and the owner's stranger warning spare them.
    func isOwnerOrFriend(_ key: ReferenceKey, ofInterior cell: FormID) -> Bool
    /// The cell `key` stands in when it is `key`'s own: the owner is its `NPC_` base, or a
    /// faction in which it has the needed rank.
    func ownedCell(of key: ReferenceKey) -> CellSceneLocation?
    /// Whether `reference` itself names `actor` as its owner. The owner of its cell does not
    /// count, and neither does a reference with no owner.
    func owns(_ actor: ReferenceKey, _ reference: ReferenceKey) -> Bool
    var crimeTexts: CrimeTexts { get }
    var isPlayerPursued: Bool { get }
    func isPursuing(_ actor: ReferenceKey) -> Bool
    /// The criminal that `actor` chases, such as a guard after an alarm.
    func chasedCriminal(by actor: ReferenceKey) -> ReferenceKey?
    var isPlayerTrespassing: Bool { get }
    var isPlayerWarnedToLeave: Bool { get }
    /// The lock list of the player's cell is active, so the player may not wait or sleep.
    var isLockListActive: Bool { get set }
    var jailStay: JailStay? { get }
    func killStatus(of victim: ReferenceKey, by killer: ReferenceKey?) -> StoryKillStatus
    func ownershipVerdict(on reference: ReferenceKey) -> OwnershipVerdict
    func reportAssault(on target: ReferenceKey, wasHostile: Bool, aggressor: ReferenceKey)
    /// A seen vampire feed makes `victim` angry with the player, and costs no bounty. Members
    /// of the faction for willing victims do not mind.
    func reportVampireFeed(on victim: ReferenceKey)
    /// An object struck `victim` and nobody gets its death, so a kill now is no murder.
    func noteStrikeWithoutKiller(on victim: ReferenceKey)
    @discardableResult func reportLockpicking(of lock: ReferenceKey) -> Int32
    func reportMurder(of victim: ReferenceKey, by killer: ReferenceKey?)
    var reporter: CrimeReporter? { get }
    func restoreJailStay(_ stay: JailStay?)
    var scriptedOwner: ((ReferenceKey) -> ReferenceOwner??)? { get set }
    var scriptedOwnerRevision: (() -> UInt64)? { get set }
    /// Whether the owner opened the interior cell `key`, or a script made it public.
    var scriptedCellOpened: ((ReferenceKey) -> Bool)? { get set }
    func theftBounty(of item: FormID, from reference: ReferenceKey) -> Int32
    func advanceTrespass(by seconds: Double)
    @discardableResult func serveSentence() -> Bool

    func advanceReports(by seconds: Double)

    func advanceJail()

    func advanceGuardResponse() -> [CrimeCommand]

    func assistStanding(of actor: ReferenceKey, judgedBy helper: ReferenceKey)
        -> CrimeAssistStanding

    func isGuard(_ key: ReferenceKey) -> Bool

    /// Whether `key` is a guard on the alarm package.
    func answersAlarmAsGuard(_ key: ReferenceKey) -> Bool

    func attacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool
}

/// The default arguments a protocol requirement cannot carry.
extension CrimePort {
    public func reportAssault(on target: ReferenceKey, wasHostile: Bool) {
        reportAssault(on: target, wasHostile: wasHostile, aggressor: .player)
    }
}
