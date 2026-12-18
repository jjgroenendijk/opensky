// What one mover step tells the world: its drive, saves, doors, and a landing.

import OpenSkyFormatsESM
public import OpenSkyPlayer
public import OpenSkyWorldInterface

public struct NPCMoverEmissions {
    public var drive: NPCLocomotionDriveUpdate?
    var persistence: [NPCMovementPersistence] = []
    var doors: [(actor: ReferenceKey, reference: FormID)] = []
    /// A fall of the mover's actor that ended this step.
    public var landing: WalkLanding?
}
