// The list of what the player did a moment ago, which NPCs comment on.
// See docs/skyrim/dialogue/player-comments.md#the-acts.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One kind of act, with its `GetPlayerAction` number. Nothing records act 5, the jump.
nonisolated public enum PlayerAct: Int, CaseIterable, Sendable {
    case swing = 1
    case projectileSpell = 2
    case shot = 3
    case grab = 4
    case pushObject = 6
    case standOnFurniture = 7
    case zoom = 8
    case destroy = 9
    case lookAtLocked = 10
    case lookAtActorSneaking = 11
    case selfSpell = 12
    case shout = 13

    public var line: NPCSpeechLine {
        switch self {
        case .swing: .playerAction("SWMW")
        case .projectileSpell: .playerAction("PCPS")
        case .shot: .playerAction("FIWE")
        case .grab: .playerAction("ZKEY")
        case .pushObject: .knockOver
        case .standOnFurniture: .playerAction("STOF")
        case .zoom: .playerAction("PIRN")
        case .destroy: .playerAction("DEOB")
        case .lookAtLocked: .playerAction("LOOB")
        case .lookAtActorSneaking: .playerAction("PICT")
        case .selfSpell: .playerAction("PCSS")
        case .shout: .playerAction("PCSH")
        }
    }

    /// Only who may use the object minds the act.
    public var needsOwner: Bool {
        self == .grab || self == .pushObject
    }

    public var needsCrosshair: Bool {
        switch self {
        case .grab, .destroy, .lookAtLocked, .lookAtActorSneaking: true
        default: false
        }
    }

    /// Stays in the list until the player stops, however long that is.
    var isHeld: Bool {
        self == .grab || self == .standOnFurniture
    }
}

nonisolated public struct PlayerActs: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let act: PlayerAct
        public let object: ReferenceKey?
        fileprivate var until: Double

        public init(act: PlayerAct, object: ReferenceKey? = nil, until: Double = .infinity) {
            self.act = act
            self.object = object
            self.until = until
        }
    }

    static let seconds: Double = 1

    /// From the oldest to the newest.
    private var entries: [Entry] = []

    public init() {}

    /// - Returns: false when the same act on the same object is still in the list. Its second
    ///   then starts again.
    public mutating func record(_ act: PlayerAct, on object: ReferenceKey?, now: Double) -> Bool {
        drop(at: now)
        let until = act.isHeld ? .infinity : now + Self.seconds
        if let known = entries.firstIndex(where: { $0.act == act && $0.object == object }) {
            entries[known].until = until
            return false
        }
        entries.append(Entry(act: act, object: object, until: until))
        return true
    }

    /// The player stopped it, or it had its one try.
    public mutating func remove(_ act: PlayerAct) {
        entries.removeAll { $0.act == act }
    }

    public mutating func newest(now: Double) -> Entry? {
        drop(at: now)
        return entries.last
    }

    private mutating func drop(at now: Double) {
        entries.removeAll { now >= $0.until }
    }
}
