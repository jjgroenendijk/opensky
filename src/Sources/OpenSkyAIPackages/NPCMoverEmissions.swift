// What one mover step tells the world: its drive, saves, doors, and a landing.

import OpenSkyFormatsESM
public import OpenSkyPlayer
public import OpenSkyWorldInterface

public struct NPCMoverEmissions {
    public var drive: NPCLocomotionDriveUpdate?
    var persistence: [NPCMovementPersistence] = []
    var doors: [(actor: ReferenceKey, reference: FormID)] = []
    /// The mover tested its door box in this step, and the door it must use.
    var doorTest: (wasMade: Bool, order: FormID?) = (false, nil)
    /// A fall of the mover's actor that ended this step.
    public var landing: WalkLanding?
}
