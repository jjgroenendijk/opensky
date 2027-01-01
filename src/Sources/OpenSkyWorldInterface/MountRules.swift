import Foundation
import simd

nonisolated public enum MountRefusal: String, Equatable, Sendable {
    case alreadyRiding = "the player already rides"
    case dead = "it is dead"
    case knockedDown = "it is knocked down"
    case notMount = "it is not a mount"
    case tooFar = "it is too far away"
    case noSaddle = "its skeleton has no saddle bone"
    case flying = "it flies"
    case wrongPlace = "no dragon is ridden here"
    case needsPerk = "Allow Mount Actor does not pass for it"
    case ridden = "somebody rides it"
    case notLoaded = "it is not loaded"
}

/// What kind of actor a mount is. It picks the graph events of the mount and dismount.
nonisolated public enum MountKind: String, Equatable, Sendable {
    case horse
    case dragon
}
