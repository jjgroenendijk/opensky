// What the combat groups of a `FakeCombatWorld` know of their targets: every group shares one
// record of a target, taken from what the world says its observers are aware of.

import OpenSkyActorsInterface
@testable public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
@testable public import OpenSkyPerceptionInterface

@MainActor
public final class FakeCombatGroups: CombatGroupWorld {
    private unowned let world: FakeCombatWorld
    /// A record set here replaces the one the world's awareness gives.
    public var records: [ReferenceKey: CombatTargetRecord] = [:]
    public var places: [ReferenceKey: CombatTargetPlace] = [:]
    /// Pairs, in either order, that share a faction with the Special Combat flag.
    public var specialPairs: Set<Set<ReferenceKey>> = []
    /// The actors that a flee package makes run.
    public var inFlight: Set<ReferenceKey> = []
    /// The actors that keep their fight in no loaded cell.
    public var staying: Set<ReferenceKey> = []
    public var helpless: Set<ReferenceKey> = []
    public var arresting: Set<ReferenceKey> = []
    /// The actors whose race keeps them on the other side of the water line.
    public var cutOffByWater: Set<ReferenceKey> = []
    public private(set) var flights: [CombatFoePair] = []
    public private(set) var merges: [[Int]] = []
    public private(set) var copies: [[Int]] = []
    /// The targets somebody detected before, which can be lost.
    private var noticed: Set<ReferenceKey> = []

    init(world: FakeCombatWorld) {
        self.world = world
    }

    public func record(of target: ReferenceKey, group _: Int) -> CombatTargetRecord {
        if let record = records[target] {
            return record
        }
        let pairs = world.pairAwareness.filter { $0.key.target == target }.map(\.value)
        let views = pairs.isEmpty ? Array(world.awareness.values) : pairs
        let position = target == .player
            ? world.player.feet : world.combatActor(key: target)?.feet
        if let view = views.first(where: \.isDetected) {
            noticed.insert(target)
            return .noticed(at: view.lastKnownPosition ?? position ?? .zero)
        }
        var record = CombatTargetRecord()
        record.lastKnown = views.compactMap(\.lastKnownPosition).first
        record.phase = noticed.contains(target) ? .lost : .hidden
        return record
    }

    public func mergeRecords(of incoming: Int, into receiver: Int) {
        merges.append([incoming, receiver])
    }

    public func copyRecords(of group: Int, to other: Int) {
        copies.append([group, other])
    }

    public func isHelpless(_ key: ReferenceKey) -> Bool {
        helpless.contains(key)
    }

    public func isArrestingPlayer(_ key: ReferenceKey) -> Bool {
        arresting.contains(key)
    }

    public func reaches(targetThatSwims _: Bool, _ key: ReferenceKey) -> Bool {
        !cutOffByWater.contains(key)
    }

    public func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool {
        world.combatAwareness(of: observer, toward: target).state != .unaware
    }

    public func playerDetects(_ key: ReferenceKey) -> Bool {
        !world.unseenByPlayer.contains(key)
    }

    public func sight(of target: ReferenceKey, by observer: ReferenceKey) -> CombatTargetSight {
        let sees = world.combatAwareness(of: observer, toward: target).isDetected
        return CombatTargetSight(isSeen: sees, isInViewCone: sees)
    }

    public func place(of target: ReferenceKey, for _: ReferenceKey) -> CombatTargetPlace {
        places[target] ?? CombatTargetPlace()
    }

    public func staysInFight(_ key: ReferenceKey) -> Bool {
        staying.contains(key)
    }

    public func shareSpecialCombat(_ one: ReferenceKey, _ other: ReferenceKey) -> Bool {
        specialPairs.contains([one, other])
    }

    /// A stored hostility is the mark a blow of the player left.
    public func isAngry(_ key: ReferenceKey) -> Bool {
        world.hostility[key] == .hostile
    }

    public func startFlight(of key: ReferenceKey, from foe: ReferenceKey) {
        flights.append(CombatFoePair(observer: key, target: foe))
        inFlight.insert(key)
    }

    public func isInFlight(_ key: ReferenceKey) -> Bool {
        inFlight.contains(key)
    }
}
