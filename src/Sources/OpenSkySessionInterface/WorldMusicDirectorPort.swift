public import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `WorldMusicDirector`.
public protocol WorldMusicDirectorPort: AnyObject {
    var readout: MusicReadout { get }
    @discardableResult func addScriptedMusic(_ id: FormID) -> MusicRefusal?
    @discardableResult func addInterfaceMusic(named name: String) -> Bool
    func handleMusicContext(_ context: MusicContext)
    @discardableResult func playDiscoveryMusic(markerType: UInt8) -> MusicRefusal?
    @discardableResult func playSpecialMusic(_ kind: SpecialMusic) -> MusicRefusal?
    /// Pauses nest; the music plays again once every pause has ended.
    func pauseMusic()
    func removeScriptedMusic(_ id: FormID)
    func resumeMusic()
    @discardableResult func setCombatActive(_ active: Bool) -> MusicRefusal?
}
