// What the object type numbers of a package match
// (docs/skyrim/formats/packages.md#pkcu-and-public-data).

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// What one reference in the world is, for an object type.
nonisolated public struct PackageObjectFacts: Equatable, Sendable {
    public var recordType: FourCC?
    public var isActor = false
    public var isFood = false
    public var weapon: Weapon.AnimationType?
    /// A tree or a plant with an ingredient.
    public var givesProduce = false
    /// The animation types of its free and taken seats.
    public var seatAnimations: Set<UInt16> = []

    public init() {}
}

nonisolated public enum PackageObjectType {
    private static let flora: UInt32 = 9
    private static let wearable: Set<FourCC> = ["WEAP", "ARMO", "AMMO"]

    /// The numbers that one record type answers. No reference has a spell or a shout as
    /// its base, so 21 to 24 and 28 match nothing here.
    private static let records: [UInt32: Set<FourCC>] = [
        1: ["ACTI"], 2: ["ARMO"], 3: ["BOOK"], 4: ["CONT"], 5: ["DOOR"], 6: ["INGR"],
        7: ["LIGH"], 8: ["MISC"], 9: ["FLOR"], 10: ["FURN"], 11: ["WEAP"], 12: ["AMMO"],
        13: ["KEYM"], 14: ["ALCH"], 16: wearable, 17: wearable
    ]

    /// The numbers whose things actors and containers can hold, so a Find looks in them too.
    /// Number 0 matches everything, and whether it looks in holders is not known.
    public static func isCarried(_ number: UInt32) -> Bool {
        switch number {
        case 2, 3, 6, 7, 8, 11 ... 17, 19, 20: true
        default: false
        }
    }

    public static func matches(_ number: UInt32, _ facts: PackageObjectFacts) -> Bool {
        if number == flora, facts.recordType == "TREE" {
            return facts.givesProduce
        }
        if let types = records[number] {
            return facts.recordType.map(types.contains) ?? false
        }
        switch number {
        case 0: return true
        case 15: return facts.isFood
        case 19: return facts.recordType == "WEAP" && !isRanged(facts.weapon)
        case 20: return isRanged(facts.weapon)
        case 25: return facts.isActor
        case 26: return facts.seatAnimations.contains(FurnitureSeat.sleepAnimation)
        case 27: return facts.seatAnimations.contains(FurnitureSeat.sitAnimation)
        default: return false
        }
    }

    private static func isRanged(_ weapon: Weapon.AnimationType?) -> Bool {
        switch weapon {
        case .bow, .crossbow, .staff: true
        default: false
        }
    }
}
