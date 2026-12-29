public import OpenSkyFormatsESM

/// The thing a fighter picks up, for the state readout.
nonisolated public struct CombatPickupReadout: Equatable, Sendable {
    /// The thing on the ground, or the container or body that holds it.
    public let reference: ReferenceKey
    public let item: FormID
    /// `walk`, `arrival`, `putAway`, `pause`, or `clip`.
    public let stage: String

    public init(reference: ReferenceKey, item: FormID, stage: String) {
        self.reference = reference
        self.item = item
        self.stage = stage
    }
}
