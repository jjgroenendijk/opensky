// An actor's far-away model: an `ARMO` it wears while the camera is far.
// See docs/skyrim/formats/actors.md, the `NPC_` fields.

public import OpenSkyFormatsESM

/// The `NPC_` `ANAM` armour and the `DNAM` distance past which it shows.
nonisolated public struct FarAwayModel: Equatable, Sendable {
    public let armor: FormID
    public let distance: Float

    /// Nil without an armour or with distance 0, which turns the model off.
    public init?(armor: FormID?, distance: Float) {
        guard let armor, distance > 0 else { return nil }
        self.armor = armor
        self.distance = distance
    }

    public enum Change: Equatable, Sendable {
        /// Add one armour if the actor has none, and equip it.
        case show
        /// Take every copy of the armour out of the inventory.
        case hide
    }

    /// What to do for an actor `cameraDistance` units from the camera.
    public func change(cameraDistance: Float, carried: Int32, worn: Bool) -> Change? {
        if cameraDistance > distance {
            return worn ? nil : .show
        }
        return carried > 0 ? .hide : nil
    }
}

nonisolated extension ActorTemplateResolver {
    /// `ANAM` and its distance, through `useTraits` (docs/skyrim/actors/actor-resolution.md).
    public func resolveFarAwayModel(base: FormID) throws -> FarAwayModel? {
        let (npcs, _) = try resolveChain(base: base)
        return resolveField(in: npcs, flag: .useTraits) {
            ActorSourcedField(
                value: FarAwayModel(
                    armor: $0.details.farAwayModel, distance: $0.stats.farAwayModelDistance
                ),
                source: $0.formID
            )
        }.value
    }
}
