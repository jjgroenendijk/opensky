public import simd

/// One change to the session outside the door motion.
nonisolated public enum SequenceDoorCommand: Equatable, Sendable {
    /// A text key the door's sequence passed, such as `Sound: DRSWoodGateHelgenOpen`.
    case textKey(String, reference: UInt32)
    /// Each leaf's model-frame move from rest, or nil when the door left.
    case setLeaves([float4x4]?, reference: UInt32)
    /// The `Open` sequence of a used load door reached its stop time.
    case loadDoorOpened(reference: UInt32)
    /// A used load door left before its `Open` sequence ended.
    case loadDoorLeft(reference: UInt32)
}
