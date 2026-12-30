public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
public import simd

/// What the world adapters use of `NodeControllerCoordinator`.
public protocol NodeControllerPort: AnyObject {
    func sync()
    func tick(deltaTime: Float)
    func nodes(of reference: UInt32) -> [NodeControllerNodeRow]?
    func posedNode(of reference: UInt32, named name: String) -> float4x4?
    var references: [UInt32] { get }
    func playGamebryoSequence(
        _ name: String, on reference: UInt32, startOver: Bool, easeIn: Float
    ) -> GamebryoSequencePlay
    func savedSequences() -> [ReferenceKey: SavedObjectSequence]
    func restoreSequences(_ saved: [ReferenceKey: SavedObjectSequence])
}
