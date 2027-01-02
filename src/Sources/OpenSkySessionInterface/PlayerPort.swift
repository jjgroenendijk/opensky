public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `PlayerCoordinator`.
public protocol PlayerPort: AnyObject {
    func drainClipLoads()
    var eyeTextureSet: FormID? { get set }
    var failureReason: String? { get }
    var firstPersonSnapshot: FirstPersonSnapshot { get }
    var graphProject: String? { get }
    var isSneaking: Bool { get set }
    func playIdle(named name: String, state: String?)
    var raceGraphFailureReason: String? { get }
    func refreshBody()
    /// Called once a save is restored, before its actors show.
    func saveLoaded()
    /// What a save keeps of the player's graphs.
    func savedGraphs() -> SavedActorGraphs?
    /// Starts the player's graphs again, from `saved` when it fits them.
    func restoreGraphs(_ saved: SavedActorGraphs?)
}
