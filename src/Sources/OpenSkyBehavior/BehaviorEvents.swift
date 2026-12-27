// The event queue one behavior graph instance owns. Events are declared by index
// in `hkbBehaviorGraphData`. An event raised during a pass of an update waits for the next
// pass, so two instances with the same inputs fire the same events in the same order. See
// docs/skyrim/animation/behavior-runtime.md#the-order-of-events.

import Foundation
public import OpenSkyFormatsAnimation

/// One raised event: which index, what it is called, and the string payload
/// the authored data attached to it, if any.
nonisolated public struct BehaviorEvent: Hashable, Sendable {
    public let id: Int
    public let name: String?
    public let payload: String?

    public init(id: Int, name: String? = nil, payload: String? = nil) {
        self.id = id
        self.name = name
        self.payload = payload
    }

    /// The name with the payload after a dot, as a clip annotation writes them.
    public var text: String? {
        name.map { name in payload.map { name + "." + $0 } ?? name }
    }
}

/// The two-phase event queue of one instance. `pending` holds what the next pass will see;
/// `active` holds what the pass in progress may test.
nonisolated public struct BehaviorEventQueue: Equatable, Sendable {
    /// Declared name per event index; nil where the graph declares none.
    public let names: [String?]
    /// Lowercased name -> index. First declaration wins, as in `BehaviorVariableStore`.
    /// The game matches names without case: `trapbase` raises `loop` on a graph that
    /// declares `Loop`.
    private let indexByName: [String: Int]
    /// The events the graph flags as sync points (`hkbEventInfo` flag 0x2).
    public let syncPointIDs: Set<Int>
    static let syncPointFlag: UInt32 = 0x2
    /// The events the graph flags as silent (`hkbEventInfo` flag 0x1), which no clip raises.
    let silentIDs: Set<Int>
    static let silentFlag: UInt32 = 0x1

    /// The events of the update's earlier passes.
    private var seen: Set<BehaviorEvent> = []
    /// While true, an event the update already saw is not raised again. A modifier that raises
    /// an event on every evaluation raises it once per update this way.
    var dropsRepeats = false
    /// While true, nothing is raised or heard: the node that runs is on the silent side of a
    /// blend (docs/skyrim/animation/behavior-state-machines.md#events-during-a-crossfade).
    var isMuted = false
    /// The events the running node hears.
    var heard: [BehaviorEvent] {
        isMuted ? [] : active
    }

    /// Raised but not yet promoted into an update.
    public private(set) var pending: [BehaviorEvent] = []
    /// Visible to the update in progress, in raise order.
    public private(set) var active: [BehaviorEvent] = []

    /// Cap on `pending`, so a modifier that raises an event every update
    /// without anything consuming it cannot grow the queue without bound. The
    /// oldest entries are dropped, because the newest state is the useful one.
    public static let capacity = 256

    public init(data: HKBBehaviorGraphData?) {
        let declared = data?.stringData?.eventNames ?? []
        let count = max(declared.count, data?.eventFlags.count ?? 0)
        var names = [String?](repeating: nil, count: count)
        for (index, name) in declared.enumerated() where index < count {
            names[index] = name
        }
        self.names = names
        var byName: [String: Int] = [:]
        for (index, name) in names.enumerated() {
            guard let name, byName[name.lowercased()] == nil else { continue }
            byName[name.lowercased()] = index
        }
        indexByName = byName
        let flags = data?.eventFlags ?? []
        syncPointIDs = Self.ids(in: flags, with: Self.syncPointFlag)
        silentIDs = Self.ids(in: flags, with: Self.silentFlag)
    }

    private static func ids(in flags: [UInt32], with flag: UInt32) -> Set<Int> {
        Set(flags.indices.filter { flags[$0] & flag != 0 })
    }

    /// True when the graph declares an event spelled exactly `name`, case included.
    public func declaresExactly(_ name: String) -> Bool {
        index(of: name).flatMap { self.name(at: $0) } == name
    }

    public func index(of name: String) -> Int? {
        indexByName[name.lowercased()]
    }

    /// The declared name of the event at `id`, or nil.
    public func name(at id: Int) -> String? {
        names.indices.contains(id) ? names[id] : nil
    }

    /// Drops every event that waits for a pass.
    mutating func discardPending() {
        pending = []
    }

    /// Drops every queued and active event, so a restarted graph hears none of them.
    public mutating func discardAll() {
        pending = []
        active = []
    }

    // MARK: - Raising

    /// Queues the event at `id` for the next update. An id outside the declared
    /// range is dropped: Havok spells "no event" as -1, and a modded graph
    /// naming an index this graph does not declare has nothing to raise.
    public mutating func raise(id: Int, payload: String? = nil) {
        guard names.indices.contains(id) else { return }
        append(BehaviorEvent(id: id, name: names[id], payload: payload))
    }

    private mutating func append(_ event: BehaviorEvent) {
        guard !isMuted, !dropsRepeats || !seen.contains(event) else { return }
        pending.append(event)
        if pending.count > Self.capacity {
            pending.removeFirst(pending.count - Self.capacity)
        }
    }

    /// Queues the event called `name`. Returns false when the graph declares no
    /// such event, so a caller wiring engine state can report the miss.
    @discardableResult
    public mutating func raise(named name: String, payload: String? = nil) -> Bool {
        guard let id = index(of: name) else { return false }
        raise(id: id, payload: payload)
        return true
    }

    /// The id of an event this graph does not declare but a graph it references does. No
    /// transition, counter, or pose matcher here holds it, so only the name travels down.
    public static let undeclaredId = Int.min

    /// Queues an event by name alone, for the referenced graph that declares it.
    public mutating func raise(undeclared name: String, payload: String? = nil) {
        append(BehaviorEvent(id: Self.undeclaredId, name: name, payload: payload))
    }

    // MARK: - Update phases

    /// Promotes everything raised since the last pass into the active set, each event with the
    /// same payload once, and clears the pending set. Returns the newly active events in raise
    /// order. `isSettling` marks a later pass of the same update.
    @discardableResult
    public mutating func beginUpdate(isSettling: Bool = false) -> [BehaviorEvent] {
        if !isSettling {
            seen = []
        }
        var added: Set<BehaviorEvent> = []
        active = pending.filter { added.insert($0).inserted }
        seen.formUnion(added)
        pending = []
        return active
    }

    /// Ends the update, clearing what nodes could test this frame. Returns the
    /// events the update saw, which is the fired-event half of the output
    /// contract 14.4 through 14.6 consume.
    @discardableResult
    public mutating func endUpdate() -> [BehaviorEvent] {
        let fired = active
        active = []
        return fired
    }

    /// True when `id` was raised before the pass in progress began.
    func isActive(id: Int) -> Bool {
        guard id >= 0 else { return false }
        return heard.contains { $0.id == id }
    }
}
