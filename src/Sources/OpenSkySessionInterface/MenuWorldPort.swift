public import OpenSkyActorsInterface
public import OpenSkyAgentControl
public import OpenSkyFormatsESM
public import OpenSkyQuestsInterface
public import OpenSkySaveInterface
public import OpenSkyScriptingInterface

/// What the world adapters use of `MenuWorldAdapter`.
public protocol MenuWorldPort: AnyObject, PapyrusMenuBridge {
    func refreshTitleBackdrop()
    var playerIdentity: PlayerIdentityState? { get }
    var playerNameAndRace: (name: String, race: String) { get }
    func race(of actor: ReferenceKey) -> FormID?
    func race(ofBase base: FormID) -> FormID?
    /// The `SHRT` short name of an actor base, or nil when it has none.
    func shortName(ofBase base: FormID) -> String?
    /// The display name of an actor base's race.
    func raceName(ofBase base: FormID) -> String?
    /// The `ACBS` flags of the NPC the actor was rolled from.
    func recordFlags(of actor: ReferenceKey) -> ActorBase.Flags?
    /// The `ATKD` attacks the actor uses now (docs/skyrim/combat/attack-data.md).
    func attacks(of actor: ReferenceKey) -> [RaceAttack]
    func restorePlayerPlace(_ place: SavePlayerPlace)
    @discardableResult func setRace(of actor: ReferenceKey, to race: FormID?) -> Bool
    func teleportPlayer(_ target: AgentTeleportTarget, openingRaceMenu: Bool)
    /// Starts a new game at a chosen place, as the launcher's Play does.
    func startNewGame(_ request: AgentNewGameRequest) throws(AgentFailure)
    /// The last new game started at a chosen place; nil before the first.
    var lastNewGame: AgentNewGameRequest? { get }
    /// The names the journal's "Favorite" stats show, by stat name.
    func journalFavorites(_ stats: MiscStatsState) -> [String: String]
}
