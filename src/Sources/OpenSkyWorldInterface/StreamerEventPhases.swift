public import OpenSkyGameData

/// A use-key activation that passed the gate.
public enum InteractionStep: Int, FramePhase {
    /// The engine's own activation sound comes first.
    case audio
    /// Papyrus `OnActivate`.
    case scripts
    /// The player's last ridden horse stays behind at an automatic door.
    case lastHorse
    /// Last but one: the sound and the recorded activation land before the item leaves.
    case worldItems
    /// Agent control's event tap reads the outcome of the steps above.
    case agentEvents
}

/// A cell joined the live world.
public enum CellAttachStep: Int, FramePhase {
    /// Cell reset decides which references reset before the scripts see the cell.
    case resetPrepare
    /// Each new or reset actor and container freezes the level its leveled lists roll at.
    case leveledRolls
    /// An actor that wears nothing dresses, after its lists have their level.
    case bareActors
    /// A cell with a lock list locks its locks.
    case lockList
    /// The scripts attach to the cell's references.
    case scripts
    /// The reset events queue after the scripts attached.
    case resetEnqueue
    /// The cell's placed sounds, such as its lights' loops.
    case audio
    case agentEvents
}

/// A cell left the live world.
public enum CellDetachStep: Int, FramePhase {
    case scripts
    case reset
    case hazards
    case audio
    case agentEvents
}

/// A use-key press the gate refused.
public enum ActivationRefusalStep: Int, FramePhase {
    /// First, because `OnActivate` comes before the object's own use.
    case scripts
    case lockpicking
    case mount
    case notice
    case agentEvents
}

/// The checks a press passes before it activates. The first refusal wins.
public enum ActivationGateStep: Int, FramePhase {
    /// A rider cannot open a door.
    case mount
    /// A beast cannot take items or talk.
    case beastForm
    /// "Parent Activate Only", then an activation a script blocked.
    case activation
    case lock
    /// Actor state, used furniture, and combat (`ActivationRefusalRule`).
    case ownUse
    /// Last, because the first use of a stuck projectile changes it.
    case projectile
}
