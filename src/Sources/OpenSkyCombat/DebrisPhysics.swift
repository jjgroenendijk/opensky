// The moving bodies of physics debris. See docs/skyrim/formats/explosions.md#debr.

import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyPhysics
public import simd

/// The loose bodies of the world, which debris joins.
@MainActor
public protocol DebrisBodies {
    /// Adds the body of a piece at rest; nil where no cell is loaded.
    func addDebris(
        _ definition: DynamicBodyDefinition,
        at pose: (position: SIMD3<Float>, orientation: simd_quatf)
    ) -> ReferenceKey?
    /// Nil once the cell the body lay in is gone.
    func debrisBody(_ key: ReferenceKey) -> DynamicBody?
    func removeDebris(_ key: ReferenceKey)
}

/// The collision models debris takes its bodies from, and the bodies it joins.
@MainActor
public struct DebrisPhysics {
    let collisionModels: NIFCollisionLibrary
    let bodies: any DebrisBodies

    public init(collisionModels: NIFCollisionLibrary, bodies: any DebrisBodies) {
        self.collisionModels = collisionModels
        self.bodies = bodies
    }

    /// `piece` with the body its model describes. A particle piece gets none, nor does a
    /// model without a body that can move: such a piece stays where it is.
    func embodied(_ piece: DebrisPiece) -> DebrisPiece {
        guard
            piece.isPhysics,
            let model = attempt({ try collisionModels.model(path: piece.path) }),
            let definition = DynamicBodyDefinition(
                bodies: model.bodies, referenceScale: piece.scale
            )
        else { return piece }
        var piece = piece
        piece.bodyKey = bodies.addDebris(definition, at: (piece.position, piece.rotation))
        return piece
    }

    /// Moves `piece` to its body, and takes the body away with an expired piece.
    func follow(_ piece: inout DebrisPiece) {
        guard let key = piece.bodyKey else { return }
        if piece.isExpired {
            bodies.removeDebris(key)
        } else if let body = bodies.debrisBody(key) {
            piece.follow(body)
        }
    }
}
