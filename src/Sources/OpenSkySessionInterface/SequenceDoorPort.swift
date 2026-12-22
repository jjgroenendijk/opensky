public import OpenSkyWorldInterface

/// What the world adapters use of `SequenceDoorCoordinator`.
public protocol SequenceDoorPort: AnyObject {
    func openStateCode(of reference: UInt32) -> Int32?
    /// Opens a load door the player used. False when it has no sequence to wait for.
    func swingOpen(_ reference: UInt32) -> Bool
    /// Whether a used load door still plays its `Open` or `Close` sequence.
    func isLoadDoorMoving(_ reference: UInt32) -> Bool
    func sync() -> [SequenceDoorCommand]
    func tick(deltaTime: Float) -> [SequenceDoorCommand]
}
