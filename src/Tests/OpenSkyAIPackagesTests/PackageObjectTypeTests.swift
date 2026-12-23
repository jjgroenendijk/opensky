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

    @Test func zeroIsEverything() {
        #expect(PackageObjectType.matches(0, PackageObjectFacts()))
        #expect(Self.numbers { _ in }.isEmpty)
    }
}
