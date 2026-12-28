// The run order of every per-frame step. A frame runs `FrameStep` after the
// camera moves, then `AssetDrain`, then `WorldTickStep` after the clock.

import Foundation
public import OpenSkyGameData
import OpenSkyWorldInterface

/// Off-main loader results, drained before the world tick, paused or not.
public enum AssetDrain: Int, FramePhase {
    case animationClips
    case menuMovies
    case scripts
    case audio
    case playerBody
    case vehicleWheels
    case modelNodes
    case cinematicTracks
    case loadingCameraPaths
    case loadingModelMarkers
}

/// The world simulation, after the game clock advances. The delta is zero
/// on a paused frame.
public enum WorldTickStep: Int, FramePhase {
    /// Before scripts, so the Survival Mode plugin sees the answer before it asks.
    case survivalMode
    /// After the clock moved, so a day that passed this frame counts this frame.
    case miscStats
    case scripts
    /// Magic effects write through actor values, so these come first.
    case actorValues
    case magicEffects
    /// After the magic effects, so a water breathing effect that started this frame counts.
    case breath
    case archery
    /// Before the ragdolls step, so a held body moves with this frame's spring.
    case grab
    case ragdoll
    /// Reads what melee, archery, and the ragdolls did this frame.
    case combatLoop
    /// Before the packages, so an actor enabled again picks its package in the same frame.
    case enabledActors
    /// Package conditions read quest, actor, and reference state.
    case packages
    /// After the packages, so a commanded follower's walk reads this frame's moves.
    case followerCommands
    case perception
    case idles
    /// Before the vehicles, which place a player who takes the ride of a loaded save.
    case savedRide
    /// After the idles, so a dismount clip waits for its first mark check, and before the
    /// actor graphs, so its events reach both graphs in the same frame.
    case riderDismounts
    /// Before the actor graphs, so a flight's events and inputs reach them in the same frame.
    case dragonFlight
    /// After the idles, so an idle's event reaches the actor's graph in the same frame.
    case actorGraphs
    case vehicles
    /// After the vehicles, so a ride that starts this frame keeps the near model.
    case farAwayModels
    /// After the vehicles, which clear the seat of a player who rides none.
    case furniture
    case objectAnimation
    /// After the actor and object graphs, so their events reach effect graphs in the same frame.
    case effectGraphs
    /// After the actor graphs, so a cape's pins follow this frame's pose.
    case cloth
    /// Samples the speaker's head bone in the same tick.
    case dialogueCamera
    /// Scenes speak through the dialogue index.
    case story
}
