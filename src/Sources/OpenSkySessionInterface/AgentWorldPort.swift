public import OpenSkyAgentControl
public import OpenSkyGameData
public import OpenSkySaveInterface

/// What the world adapters use of `AgentWorldAdapter`.
public protocol AgentWorldPort: AnyObject {
    associatedtype AgentTeleportJob: AgentTeleportJobPort
    var dataRoot: GameDataRoot? { get }
    var isWorldReady: Bool { get }
    func viewJob(_ target: AgentViewTarget) throws(AgentFailure) -> AgentTeleportJob
    func teleportJob(to target: AgentTeleportTarget) throws(AgentFailure) -> AgentTeleportJob
    func teleportJob(to place: SavePlayerPlace) throws(AgentFailure) -> AgentTeleportJob
    /// A script's move of the player. A short one stays in the loaded cells.
    func moveJob(to place: SavePlayerPlace, isShort: Bool) throws(AgentFailure)
        -> AgentTeleportJob
    /// One console-style change, as `openskycli game debug` makes it.
    func perform(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentHandling
}
