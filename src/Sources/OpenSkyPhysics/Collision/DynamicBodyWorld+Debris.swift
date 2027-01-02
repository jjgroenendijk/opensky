// The moving bodies of thrown debris. They stand for no reference, so no cell build places
// them and no save holds them. See docs/skyrim/formats/explosions.md#debr.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import simd

nonisolated extension DynamicBody {
    /// Whether two bodies can touch: two in one collision group cannot, and the bodies of
    /// one object have one group (docs/skyrim/formats/nif-collision.md).
    func meets(_ other: DynamicBody) -> Bool {
        key != other.key && (definition.collisionGroup == 0
            || definition.collisionGroup != other.definition.collisionGroup)
    }
}

nonisolated extension DynamicBodyWorld {
    /// Adds the body of one debris piece at rest, and returns its key. The body stays until
    /// `remove(_:)` takes it or the cell it lies in unloads.
    public mutating func addDebris(
        _ definition: DynamicBodyDefinition,
        at pose: (position: SIMD3<Float>, orientation: simd_quatf),
        in location: CellSceneLocation
    ) -> ReferenceKey {
        debrisTotal += 1
        // Counted down from the top, where no reference made at runtime gets.
        let key = ReferenceKey.generated(.max - debrisTotal)
        var body = DynamicBody(
            key: key, reference: FormID(0), cell: location, definition: definition,
            originPosition: pose.position, orientation: pose.orientation
        )
        body.isDebris = true
        bodies.append(body)
        bodies.sort { $0.key < $1.key }
        return key
    }

    /// The bodies of references, without the debris.
    public var referenceBodies: [DynamicBody] {
        bodies.filter { !$0.isDebris && !$0.isAnchor }
    }
}
