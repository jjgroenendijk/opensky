// The game's range gate before a melee attack: the distance now below the reach plus the
// attack travel, the two radii, and 512 (docs/skyrim/combat/attack-data.md#the-ais-pick).

@testable import OpenSkyCombat
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import Testing

@MainActor
struct AttackRangeGateTests {
    @Test func theGateOpensJustInsideReachPlus512() {
        let reach = CombatBehaviorFixture.reach
        let inside = CombatBehaviorFixture.inputs(distance: reach + 511)
        var outside = CombatBehaviorFixture.inputs(distance: reach + 512)
        #expect(inside.passesAttackRangeGate())
        #expect(!outside.passesAttackRangeGate())
        outside.attackTravel = 10
        #expect(outside.passesAttackRangeGate())
    }

    /// The example: reach 141, travel 40, and two human radii of 14 open below 721.
    @Test func theTwoRadiiWidenTheGate() {
        var inputs = CombatBehaviorFixture.inputs(distance: 720)
        inputs.reach = 141
        inputs.attackTravel = 40
        #expect(!inputs.passesAttackRangeGate())
        inputs.bodyRadii = 28
        #expect(inputs.passesAttackRangeGate())
        inputs.attackTravel = -1
        #expect(!inputs.passesAttackRangeGate())
    }

    @Test func anArcherIsNotGated() {
        var far = CombatBehaviorFixture.inputs(distance: 5000)
        #expect(!far.passesAttackRangeGate())
        far.archery = NPCArcheryRange(style: .neutral, radius: 30)
        #expect(far.passesAttackRangeGate())
    }
}

struct AttackTravelTests {
    /// Two clips: `Swing` hits at 0.5 s, where its root has moved (0, 30, 40), and
    /// `Lunge` hits at 1 s after moving 100 forward.
    private static let clips = """
    1
    1
    Behaviors\\0_Master.hkx
    1
    Swing
    7
    1
    0
    0
    1
    HitFrame:0.5

    Lunge
    8
    1
    0
    0
    1
    HitFrame:1

    """
    private static let motions = """
    7
    1
    1
    1 0 60 80
    0

    8
    2
    1
    2 0 200 0
    0

    """

    private func travel(_ attacks: [AnimationSetAttack], events: [String], scale: Float = 1)
        throws -> Float
    {
        try AttackTravel.travel(
            events: events,
            set: AnimationSet(name: "1HMSolo.txt", triggers: [], conditions: [], attacks: attacks),
            clips: AttackClipData(
                clips: AnimationDataProject(text: Self.clips),
                motions: AnimationMotionTable(text: Self.motions)
            ),
            scale: scale
        )
    }

    /// The 3D length of the root offset at the hit frame, times the scale.
    @Test func aClipsTravelIsItsRootOffsetAtTheHit() throws {
        let swing = AnimationSetAttack(event: "attackStart", hasNoTravel: false, clips: ["Swing"])
        #expect(try abs(travel([swing], events: ["attackStart"]) - 50) < 1e-4)
        #expect(try abs(travel([swing], events: ["AttackStart"], scale: 2) - 100) < 1e-4)
    }

    /// The largest attack wins, a flagged entry counts -1, and the travel starts at 0.
    @Test func theFlagGivesNoTravelAndTheLargestWins() throws {
        let swing = AnimationSetAttack(event: "attackStart", hasNoTravel: false, clips: ["Swing"])
        let lunge = AnimationSetAttack(
            event: "attackPowerStartForward", hasNoTravel: false, clips: ["Lunge", "Swing"]
        )
        let flagged = AnimationSetAttack(
            event: "attackStartSprint", hasNoTravel: true, clips: ["Lunge"]
        )
        let all = [swing, lunge, flagged]
        #expect(try abs(travel(all, events: ["attackStart", "attackPowerStartForward"]) - 100)
            < 1e-4)
        #expect(try travel(all, events: ["attackStartSprint"]) == 0)
        #expect(try travel(all, events: ["bashStart"]) == 0)
    }

    @Test func aBodyWithoutForwardSizeHasTheDefaultRadius() {
        #expect(AttackTravel.radius(forwardHalfSize: nil, scale: 1) == 16)
        #expect(AttackTravel.radius(forwardHalfSize: 14, scale: 1.5) == 21)
    }

    @Test func theProjectAndTheForwardSizeComeFromTheRecords() {
        #expect(AttackTravel.projectName(graphPath: "Actors\\Character\\DefaultMale.hkx")
            == "defaultmale")
        #expect(AttackTravel.projectName(graphPath: "Actors\\Character\\Notes.txt") == nil)
        let bounds = ObjectBounds(minimum: SIMD3(-20, -14, 0), maximum: SIMD3(20, 14, 128))
        #expect(AttackTravel.flatHalfSize(of: bounds) == SIMD2(20, 14))
    }
}
