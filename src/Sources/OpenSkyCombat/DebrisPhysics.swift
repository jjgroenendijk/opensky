// The moving bodies of physics debris. See docs/skyrim/formats/explosions.md#debr.

import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
public import OpenSkyPhysics

/// The collision models debris takes its bodies from, and the world it falls in.
@MainActor
public struct DebrisPhysics {
    let collisionModels: NIFCollisionLibrary
    /// Read each frame, because a new session brings a new world.
    let world: () -> DynamicStepWorld?

    public init(
        collisionModels: NIFCollisionLibrary, world: @escaping () -> DynamicStepWorld?
    ) {
        self.collisionModels = collisionModels
        self.world = world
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
        piece.give(definition)
        return piece
    }
}
