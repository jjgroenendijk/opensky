import Foundation
@testable import OpenSkyFormatsAnimation
import OpenSkyTagsTesting
import Testing

@Suite("Animation set data text file", .tags(.parser))
struct AnimationSetDataTests {
    /// One project with two sets: a shield set with conditions and attacks, and a set
    /// with neither.
    private static let text = [
        "1", "DefaultMaleData\\DefaultMale.txt",
        "2", "1HMShield.txt", "Chair.txt",
        "V3", "1", "WeapEquip",
        "2", "iLeftHandType", "10", "10", "iRightHandType", "1", "4",
        "2", "attackStart", "1", "2", "1HM_AttackLeft", "1HM_AttackRight",
        "bashStart", "0", "1", "Shd_Bash",
        "1", "3064642194", "1047251415", "7891816",
        "V3", "0", "0", "0", "0", ""
    ].joined(separator: "\r\n")

    @Test("each set has its triggers, conditions, and attacks")
    func sets() throws {
        let data = try AnimationSetData(text: Self.text)
        let sets = try #require(data.projects["defaultmale"])
        #expect(sets.map(\.name) == ["1HMShield.txt", "Chair.txt"])
        #expect(sets[0].triggers == ["WeapEquip"])
        #expect(sets[0].conditions == [
            AnimationSetCondition(variable: "iLeftHandType", minimum: 10, maximum: 10),
            AnimationSetCondition(variable: "iRightHandType", minimum: 1, maximum: 4)
        ])
        #expect(sets[0].attacks == [
            AnimationSetAttack(
                event: "attackStart", hasNoTravel: true,
                clips: ["1HM_AttackLeft", "1HM_AttackRight"]
            ),
            AnimationSetAttack(event: "bashStart", hasNoTravel: false, clips: ["Shd_Bash"])
        ])
    }

    @Test("each file of a set is its folder and name CRC")
    func files() throws {
        let sets = try #require(AnimationSetData(text: Self.text).projects["defaultmale"])
        #expect(sets[0].files == [
            AnimationSetFile(folder: 3_064_642_194, name: 1_047_251_415)
        ])
        // The CRC-32 of "123456789" from a start of 0, with no inversion at the end.
        #expect(AnimationSetFile.crc("123456789") == 0x2DFD_2D88)
        #expect(AnimationSetFile(path: "Meshes\\A\\Walk.HKX")
            == AnimationSetFile(path: "meshes\\a\\walk.hkx"))
        #expect(AnimationSetFile(path: "meshes\\a\\walk.hkx")
            == AnimationSetFile(
                folder: AnimationSetFile.crc("meshes\\a"), name: AnimationSetFile.crc("walk")
            ))
    }

    private static func set(
        _ name: String, _ conditions: [(String, ClosedRange<Int>)] = [], attacks: Bool = true
    ) -> AnimationSet {
        AnimationSet(
            name: name, triggers: [],
            conditions: conditions.map {
                AnimationSetCondition(
                    variable: $0.0, minimum: $0.1.lowerBound, maximum: $0.1.upperBound
                )
            },
            attacks: attacks
                ? [AnimationSetAttack(event: "attackStart", hasNoTravel: false, clips: [])] : []
        )
    }

    private static func pick(
        _ sets: [AnimationSet], right: Int, left: Int, flags: UInt32? = nil
    ) -> String? {
        AnimationSet.attackSet(
            in: sets, hands: AnimationHandTypes(right: right, left: left), equipmentFlags: flags
        )?.name
    }

    /// The human project lists its base set first, and that set has attacks too.
    @Test("a set without conditions gives no attacks to a project with more sets")
    func baseSetIsSkipped() {
        let solo = Self.set("solo", [("iRightHandType", 1 ... 4), ("iLeftHandType", 0 ... 0)])
        let sets = [Self.set("base"), solo]
        #expect(Self.pick(sets, right: 1, left: 0) == "solo")
        #expect(Self.pick(sets, right: 0, left: 0) == nil)
        #expect(Self.pick([Self.set("base")], right: 0, left: 0) == "base")
    }

    @Test("a condition on another variable passes only for a set with attacks")
    func otherVariables() {
        let mounted = ("iWantMountedWeaponAnims", 1 ... 1)
        let rider = Self.set("rider", [("iRightHandType", 1 ... 6), mounted], attacks: false)
        let foot = Self.set("foot", [("iRightHandType", 1 ... 4), mounted])
        #expect(Self.pick([rider, foot], right: 1, left: 0) == "foot")
    }

    @Test("the first set that passes ends the search, also without attacks")
    func setWithoutAttacks() {
        let bow = Self.set("bow", [("iRightHandType", 7 ... 7)], attacks: false)
        let later = Self.set("later", [("iRightHandType", 7 ... 7)])
        #expect(Self.pick([bow, later], right: 7, left: 7) == nil)
    }

    @Test("the race's flags and a type for both hands limit the pairs")
    func allowedPairs() {
        let sets = [Self.set("only")]
        #expect(Self.pick(sets, right: 5, left: 5, flags: 1 << 5) == "only")
        #expect(Self.pick(sets, right: 0, left: 0, flags: 1 << 5) == nil)
        #expect(Self.pick(sets, right: 7, left: 0) == nil)
        #expect(Self.pick(sets, right: 1, left: 12) == nil)
    }

    @Test("a set without its version line throws")
    func missingVersion() {
        let broken = Self.text.replacingOccurrences(of: "V3\r\n1\r\n", with: "V2\r\n1\r\n")
        #expect(throws: AnimationDataError.self) {
            try AnimationSetData(text: broken)
        }
    }
}
