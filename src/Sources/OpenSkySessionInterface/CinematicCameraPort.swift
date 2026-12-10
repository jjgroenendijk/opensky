public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `CinematicCameraCoordinator`.
public protocol CinematicCameraPort: AnyObject {
    var isPlaying: Bool { get }
    var playedCount: Int { get }
    /// Shot changes that glided, and those that cut.
    var shotGlides: Int { get }
    var shotCuts: Int { get }
    /// Why the last kill cam played or did not.
    var lastOutcome: String? { get }
    @discardableResult func playKillCam(
        attacker: ReferenceKey,
        target: ReferenceKey,
        remainingHostiles: Int,
        force: Bool
    ) -> Bool
    @discardableResult func startShake(source: SIMD3<Float>?, strength: Float, duration: Float)
        -> Bool
    func tick(realSeconds: Double) -> CinematicFrame
    @discardableResult func playRangedKillCam(projectile id: Int, target: ReferenceKey) -> Bool
    func killCamWasDecided(for target: ReferenceKey) -> Bool
    /// Ends a playing kill cam at once; the world runs at full speed again.
    func cancelKillCam()
}

/// The default arguments a protocol requirement cannot carry.
extension CinematicCameraPort {
    @discardableResult public func playKillCam(
        attacker: ReferenceKey,
        target: ReferenceKey,
        remainingHostiles: Int
    ) -> Bool {
        playKillCam(
            attacker: attacker,
            target: target,
            remainingHostiles: remainingHostiles,
            force: false
        )
    }
}
