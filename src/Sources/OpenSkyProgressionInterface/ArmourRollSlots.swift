// Which worn pieces the armour skill roll counts. See docs/skyrim/formats/race-data.md.

public import OpenSkyFormatsESM

/// The race's shield and body slots, from its `DATA` biped objects. Nil is "none".
nonisolated public struct ArmourRollSlots: Equatable, Sendable {
    public var shield: BodySlots?
    public var body: BodySlots?

    /// The slots of every vanilla playable race: 39 and 32.
    public static let standard = Self(shield: .shield, body: .body)

    public init(shield: BodySlots?, body: BodySlots?) {
        self.shield = shield
        self.body = body
    }

    /// How often a worn armour counts in the roll: once with a rating above 0, twice
    /// when it is the body piece, and never when it is the shield.
    public func parts(covering slots: BodySlots, rating: UInt32) -> Int {
        guard rating > 0 else { return 0 }
        if let shield, slots.overlaps(shield) {
            return 0
        }
        if let body, slots.overlaps(body) {
            return 2
        }
        return 1
    }
}
