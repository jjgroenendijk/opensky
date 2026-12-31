// The clip sets one actor's graph keeps loaded: the base set, the set of its weapons, and the
// set of its idle (docs/skyrim/animation/clip-loading.md#when-an-actor-holds-them).

import Foundation
public import OpenSkyFormatsAnimation
import OpenSkyGameData
import simd

nonisolated public final class ActorClipSets {
    /// Seconds the old weapon set stays after a change with the weapon out.
    static let weaponFadeSeconds: Float = 0.5
    /// Seconds the set of an idle stays after the idle stopped.
    static let idleKeepSeconds: Float = 1
    /// How fast an actor moves, in units a second, or turns, in radians, when it counts as on
    /// its way again after an instant stop.
    static let movingSpeed: Float = 5
    static let movingTurn: Float = .pi / 180

    /// What an idle asks for its set ahead of.
    public enum AheadUse: Sendable {
        /// The entry idle of the furniture the actor walks to.
        case furniture
        /// The turn at the start of a path.
        case turn
    }

    public enum AheadState: Sendable {
        /// The project has no set for the event.
        case noSet
        case loading
        case ready
    }

    /// A set by its place in the project, with its clips.
    private struct Held {
        let index: Int
        let clips: BehaviorClipSet
    }

    /// What picks a weapon set.
    private struct WeaponKey: Equatable {
        let hands: AnimationHandTypes
        let others: [Int?]
    }

    private struct WeaponRequest {
        let key: WeaponKey
        /// Nil when no set fits, so nothing waits.
        let set: Held?
    }

    private struct IdleSet {
        let event: String
        let set: Held
        var release = Release.whenReplaced
    }

    private enum Release {
        case whenReplaced
        /// An instant stop: the time starts when the actor moves.
        case afterMove
        case after(Float)
    }

    private let project: ProjectClipSets
    private let source: any BehaviorClipSource
    private let isPlayer: Bool
    /// Whether the graph starts only once its first sets are loaded.
    let waits: Bool
    /// The player's other graph, whose clips this one waits for too.
    public weak var companion: ActorClipSets?

    private var base: Held?
    private var weapon: Held?
    /// What the held weapon set was picked for; nil before the first.
    private var weaponKey: WeaponKey?
    private var request: WeaponRequest?
    private var fading: (set: Held, left: Float)?
    /// The hand types the game wrote and the graph does not show yet.
    private var wantedHands: AnimationHandTypes?
    private var heldEvents: [(name: String, payload: String?)] = []
    private var idle: IdleSet?
    private var ahead: [AheadUse: IdleSet] = [:]
    private var isStarted = false
    private var lastContext: BehaviorCharacterContext?

    /// The graph of an actor waits for its first sets, but not behind a loaded save.
    public init(
        project: ProjectClipSets, source: any BehaviorClipSource, isPlayer: Bool = false,
        waits: Bool = true
    ) {
        self.project = project
        self.source = source
        self.isPlayer = isPlayer
        self.waits = waits
        isStarted = !waits
        base = project.set(for: "") { _ in nil }.map {
            let priority = waits ? .background : ClipSetRank.base.priority
            return Held(index: $0, clips: project.hold($0, from: source, priority: priority))
        }
    }

    /// The names of the sets held now, for the readout.
    public var names: [String: String] {
        let held = [
            "base": base, "weapon": weapon, "nextWeapon": request?.set, "idle": idle?.set,
            "furniture": ahead[.furniture]?.set, "turn": ahead[.turn]?.set
        ]
        return held.compactMapValues { $0.map { project.sets[$0.index].name } }
    }

    /// Whether the clips of the base set are there, or there is no such set.
    public var isBaseReady: Bool {
        base?.clips.isReady ?? true
    }

    /// Whether a weapon change waits for its clips.
    public var isWaitingForWeapon: Bool {
        request != nil && wantedHands != nil
    }

    // MARK: - Idles

    /// Holds the set of the idle that `event` starts, in place of the last idle's. True when its
    /// clips are there, also for an event with no set.
    public func prepareIdle(
        _ event: String, isInstantEntry: Bool = false, in graph: BehaviorGraphInstance
    ) -> Bool {
        if idle?.event != event.lowercased() {
            let asked = ahead.first { $0.value.event == event.lowercased() }
            let rank: ClipSetRank? = isInstantEntry ? .instantFurniture : nil
            guard let set = asked?.value ?? idleSet(for: event, rank: rank, in: graph) else {
                return true
            }
            idle = set
            if let asked {
                ahead[asked.key] = nil
            }
        }
        idle?.release = .whenReplaced
        return idle?.set.clips.isReady ?? true
    }

    /// Holds the set of an idle that `event` may start soon.
    @discardableResult
    public func prepareAhead(
        _ event: String, for use: AheadUse, in graph: BehaviorGraphInstance
    ) -> AheadState {
        if ahead[use]?.event != event.lowercased() {
            ahead[use] = idleSet(for: event, in: graph)
        }
        return ahead[use].map { $0.set.clips.isReady ? .ready : .loading } ?? .noSet
    }

    public func cancelAhead(_ use: AheadUse) {
        ahead[use] = nil
    }

    private func idleSet(
        for event: String, rank: ClipSetRank? = nil, in graph: BehaviorGraphInstance
    ) -> IdleSet? {
        project.set(for: event) { Self.value($0, in: graph) }.map {
            IdleSet(
                event: event.lowercased(),
                set: held($0, rank: rank ?? (isPlayer ? .playerIdle : .actorIdle))
            )
        }
    }

    private func held(_ index: Int, rank: ClipSetRank) -> Held {
        Held(index: index, clips: project.hold(index, from: source, priority: rank.priority))
    }

    /// The idle stopped. After an instant stop its set stays until the actor moves. An actor
    /// its animation drives gets an event instead, and keeps the set when its graph takes it.
    public func idleStopped(isInstant: Bool, in graph: BehaviorGraphInstance) {
        guard case .whenReplaced = idle?.release else { return }
        guard isInstant else {
            idle?.release = .after(Self.idleKeepSeconds)
            return
        }
        if
            graph.variable(named: "bAnimationDriven")?.boolValue == true,
            graph.wouldTakeEvent(named: Self.animationDrivenEvent)
        {
            graph.raiseEvent(named: Self.animationDrivenEvent)
            return
        }
        idle?.release = .afterMove
    }

    private static let animationDrivenEvent = "StartIdleAnimationDriven"

    private func stepIdle(context: BehaviorCharacterContext, deltaTime: Float) {
        defer { lastContext = context }
        guard let release = idle?.release else { return }
        switch release {
        case .whenReplaced: return
        case .afterMove:
            guard let lastContext, Self.moves(lastContext, context, deltaTime) else { return }
            idle?.release = .after(Self.idleKeepSeconds)
        case let .after(left):
            if left > deltaTime {
                idle?.release = .after(left - deltaTime)
            } else {
                idle = nil
            }
        }
    }

    private static func moves(
        _ last: BehaviorCharacterContext, _ now: BehaviorCharacterContext, _ seconds: Float
    ) -> Bool {
        guard seconds > 0 else { return false }
        let speed = simd_distance(last.worldPosition, now.worldPosition) / seconds
        let turn = (last.worldRotation.inverse * now.worldRotation).angle
        return speed >= movingSpeed || min(turn, 2 * .pi - turn) >= movingTurn
    }
}

/// The set of the weapons, and the step of every frame.
nonisolated extension ActorClipSets {
    /// Takes a write of a hand type, which the graph shows once the new set is loaded.
    func takes(
        _ value: BehaviorVariableValue, named name: String, in graph: BehaviorGraphInstance
    ) -> Bool {
        let isRight = name == AnimationHandTypes.rightVariable
        guard
            isRight || name == AnimationHandTypes.leftVariable,
            let shown = Self.hands(in: graph) else { return false }
        var hands = wantedHands ?? shown
        if isRight {
            hands.right = value.intValue
        } else {
            hands.left = value.intValue
        }
        wantedHands = hands
        return true
    }

    /// Keeps an event that plays the new weapons' equip clip until the graph shows them.
    func takes(event: String, payload: String?, in graph: BehaviorGraphInstance) -> Bool {
        guard
            isStarted, let wantedHands, wantedHands != Self.hands(in: graph),
            let index = request?.set?.index ?? project.weaponSet(
                for: wantedHands, variable: { Self.value($0, in: graph) }
            ),
            project.sets[index].triggers
                .contains(where: { $0.caseInsensitiveCompare(event) == .orderedSame })
        else { return false }
        heldEvents.append((event, payload))
        return true
    }

    func holdsBack(event: String) -> Bool {
        heldEvents.contains { $0.name == event }
    }

    /// Runs before each update of the graph. False while the graph has to wait for its first
    /// sets.
    func step(_ graph: BehaviorGraphInstance, deltaTime: Float) -> Bool {
        stepIdle(context: graph.physics.characterContext, deltaTime: deltaTime)
        if let fading {
            self.fading = fading.left > deltaTime
                ? (fading.set, fading.left - deltaTime) : nil
        }
        stepWeapon(graph)
        if !isStarted {
            isStarted = (base?.clips.isReady ?? true) && (weapon?.clips.isReady ?? true)
        }
        return isStarted
    }

    /// Asks for the set of the wanted weapons. The player's two graphs both ask before either
    /// one updates, so each sees what the other waits for.
    public func requestWeapon(for graph: BehaviorGraphInstance) {
        guard let shown = Self.hands(in: graph) else { return }
        let key = WeaponKey(
            hands: wantedHands ?? shown,
            others: project.weaponVariables.map { Self.value($0, in: graph) }
        )
        guard key != weaponKey else {
            // The hands changed back before the set arrived.
            request = nil
            show(key.hands, in: graph)
            return
        }
        guard request?.key != key else { return }
        request = WeaponRequest(
            key: key,
            set: project.weaponSet(for: key.hands) { Self.value($0, in: graph) }.map {
                held($0, rank: isPlayer ? .playerWeapon : .actorWeapon)
            }
        )
    }

    private func stepWeapon(_ graph: BehaviorGraphInstance) {
        requestWeapon(for: graph)
        guard let request, canShow(request) else { return }
        let key = request.key
        if isStarted, let weapon, Self.isWeaponOut(in: graph) {
            // A second change drops the set that still fades.
            fading = (weapon, Self.weaponFadeSeconds)
        } else {
            fading = nil
        }
        weapon = request.set
        weaponKey = key
        self.request = nil
        show(key.hands, in: graph)
    }

    /// A change waits for its clips only when there is an old set to keep using.
    private func canShow(_ request: WeaponRequest) -> Bool {
        guard isStarted, weapon != nil, let set = request.set else { return true }
        return set.clips.isReady && companion?.isLoadingWeapon != true
    }

    private var isLoadingWeapon: Bool {
        request?.set?.clips.isReady == false
    }

    /// Writes the hand types, then sends the events that waited for them.
    private func show(_ hands: AnimationHandTypes, in graph: BehaviorGraphInstance) {
        guard wantedHands != nil else { return }
        wantedHands = nil
        graph.showHandType(hands.right, named: AnimationHandTypes.rightVariable)
        graph.showHandType(hands.left, named: AnimationHandTypes.leftVariable)
        let events = heldEvents
        heldEvents = []
        for event in events {
            graph.raiseEvent(named: event.name, payload: event.payload)
        }
    }

    // MARK: - The graph

    private static func value(_ name: String, in graph: BehaviorGraphInstance) -> Int? {
        graph.variable(named: name)?.intValue
    }

    /// Nil for a graph without hand types.
    private static func hands(in graph: BehaviorGraphInstance) -> AnimationHandTypes? {
        guard
            let right = value(AnimationHandTypes.rightVariable, in: graph),
            let left = value(AnimationHandTypes.leftVariable, in: graph)
        else { return nil }
        return AnimationHandTypes(right: right, left: left)
    }

    /// The graph holds the drawn hands' types while the weapon is out.
    private static func isWeaponOut(in graph: BehaviorGraphInstance) -> Bool {
        ["iRightHandEquipped", "iLeftHandEquipped"]
            .contains { value($0, in: graph).map { $0 != 0 } ?? false }
    }
}
