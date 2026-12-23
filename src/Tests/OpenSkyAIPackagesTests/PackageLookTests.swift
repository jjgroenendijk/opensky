// What a running package says about its actor's look target and body.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import Testing

@MainActor
struct PackageLookTests {
    private static let leader = ReferenceKey.generated(1)
    private static let target = ReferenceKey.generated(2)

    private func machine(_ kind: PackageProcedureKind) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: kind, center: .zero, radius: 100)
        setup.watched = Self.leader
        setup.targets = [Self.target]
        return PackageProcedureMachine(setup: setup)
    }

    @Test func aFollowerLooksAtItsLeaderAndAnActivatorAtItsTarget() {
        #expect(machine(.follow).lookActor == Self.leader)
        #expect(machine(.activate).lookActor == Self.target)
        #expect(machine(.wander).lookActor == nil)
        #expect(machine(.keepAnEyeOn).lookActor == nil, "only its pursuit looks")
    }

    /// A weapon step holds its target only with Headtrack Target, through its own action.
    @Test func aShoutOrSpellStepAimsAtAnExactTarget() {
        #expect(machine(.shout).exactLookTarget == Self.target)
        #expect(machine(.useMagic).exactLookTarget == Self.target)
        #expect(machine(.useWeapon).exactLookTarget == nil)
        #expect(machine(.follow).exactLookTarget == nil)
    }

    @Test func theProcedureSaysWhenTheBodyTurns() {
        #expect(machine(.activate).bodyTurn == .never)
        #expect(machine(.escort).bodyTurn == .whileStill)
        #expect(machine(.sandbox).bodyTurn == .whileStill)
        #expect(machine(.travel).bodyTurn == .unlessPlaceHolds)
        #expect(machine(.follow).bodyTurn == .always)
    }
}
