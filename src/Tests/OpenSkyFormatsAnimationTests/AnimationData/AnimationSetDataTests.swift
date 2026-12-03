import Foundation
import OpenSkyFormatsAnimation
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

    @Test("the attack set is the first that matches the hand types and has attacks")
    func attackSet() throws {
        let data = try AnimationSetData(text: Self.text)
        let shield = ["iLeftHandType": 10, "iRightHandType": 2]
        #expect(data.attackSet(project: "DefaultMale", variables: shield)?.name == "1HMShield.txt")
        #expect(data.attackSet(project: "defaultmale", variables: ["iRightHandType": 2]) == nil)
        #expect(data.attackSet(project: "wolfproject", variables: shield) == nil)
    }

    @Test("a set without its version line throws")
    func missingVersion() {
        let broken = Self.text.replacingOccurrences(of: "V3\r\n1\r\n", with: "V2\r\n1\r\n")
        #expect(throws: AnimationDataError.self) {
            try AnimationSetData(text: broken)
        }
    }
}
