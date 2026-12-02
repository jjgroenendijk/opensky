public import OpenSkyWorldInterface

/// What the world adapters use of `NodeControllerCoordinator`.
public protocol NodeControllerPort: AnyObject {
    func sync()
    func tick(deltaTime: Float)
    func nodes(of reference: UInt32) -> [NodeControllerNodeRow]?
    var references: [UInt32] { get }
    func playGamebryoSequence(
        _ name: String, on reference: UInt32, startOver: Bool, easeIn: Float
    ) -> GamebryoSequencePlay
}
