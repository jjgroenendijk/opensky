@testable import OpenSkyFactions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// A world with the player and the actors a test puts in it.
@MainActor
final class FakeFactionWorld: FactionWorld {
    var residents: [ReferenceKey] = []
    var commanders: [ReferenceKey: ReferenceKey] = [:]
    var combatTargets: [ReferenceKey: Set<ReferenceKey>] = [:]
    var children: Set<ReferenceKey> = []
    var detections: [ReferenceKey] = []
    var quietPackages: Set<ReferenceKey> = []
    var gameClock: GameClock?

    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder? {
        if key == .player {
            return .player
        }
        guard residents.contains(key), case let .plugin(_, objectID) = key else { return nil }
        return ActorValueHolder(key: key, subject: .actor(base: FormID(objectID)), cell: nil)
    }

    func residentActorKeys() -> [ReferenceKey] {
        residents
    }

    func placedActorBase(of key: ReferenceKey) -> FormID? {
        guard case let .plugin(_, objectID) = key else { return nil }
        return FormID(objectID)
    }

    func cellLocation(of _: ReferenceKey) -> CellSceneLocation? {
        nil
    }

    func commander(of key: ReferenceKey) -> ReferenceKey? {
        commanders[key]
    }

    func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        combatTargets[key] ?? []
    }

    func isChild(_ key: ReferenceKey) -> Bool {
        children.contains(key)
    }

    func packageStopsWarnings(of key: ReferenceKey) -> Bool {
        quietPackages.contains(key)
    }

    func detectAgain(_ observer: ReferenceKey) {
        detections.append(observer)
    }
}
