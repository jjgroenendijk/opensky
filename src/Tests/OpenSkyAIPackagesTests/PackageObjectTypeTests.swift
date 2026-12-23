// What an object type number of a package matches
// (docs/skyrim/formats/packages.md#pkcu-and-public-data).

import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

struct PackageObjectTypeTests {
    private static func numbers(_ change: (inout PackageObjectFacts) -> Void) -> [UInt32] {
        var facts = PackageObjectFacts()
        change(&facts)
        return (1 ... 28).filter { PackageObjectType.matches($0, facts) }
    }

    @Test func aWeaponIsRangedOrMelee() {
        #expect(Self.numbers { $0.recordType = "WEAP"
            $0.weapon = .bow
        } == [11, 16, 17, 20])
        #expect(Self.numbers { $0.recordType = "WEAP"
            $0.weapon = .oneHandSword
        }
            == [11, 16, 17, 19])
        #expect(Self.numbers { $0.recordType = "ARMO" } == [2, 16, 17])
    }

    @Test func aSeatAnActorAndFoodHaveTheirOwnNumbers() {
        #expect(Self.numbers {
            $0.recordType = "FURN"
            $0.seatAnimations = [FurnitureSeat.sleepAnimation]
        } == [10, 26])
        #expect(Self.numbers {
            $0.recordType = "FURN"
            $0.seatAnimations = [FurnitureSeat.sitAnimation]
        } == [10, 27])
        #expect(Self.numbers { $0.isActor = true } == [25])
        #expect(Self.numbers { $0.recordType = "ALCH"
            $0.isFood = true
        } == [14, 15])
    }

    /// Flora is a plant, and a tree only when it has an ingredient.
    @Test func aTreeNeedsAnIngredient() {
        #expect(Self.numbers { $0.recordType = "FLOR" } == [9])
        #expect(Self.numbers { $0.recordType = "TREE" }.isEmpty)
        #expect(Self.numbers { $0.recordType = "TREE"
            $0.givesProduce = true
        } == [9])
    }

    @Test func onlyItemsAreLookedForInHolders() {
        #expect((0 ... 28).filter(PackageObjectType.isCarried)
            == [2, 3, 6, 7, 8, 11, 12, 13, 14, 15, 16, 17, 19, 20])
    }

    @Test func zeroIsEverything() {
        #expect(PackageObjectType.matches(0, PackageObjectFacts()))
        #expect(Self.numbers { _ in }.isEmpty)
    }
}
