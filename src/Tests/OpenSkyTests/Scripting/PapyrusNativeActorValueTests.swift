// The `Actor` actor-value natives: general reads and writes, and the three
// base-and-modifier writes. Uses `PapyrusNativeActorTests`' fixture, so a
// resistance and health land in the same `ActorValueRuntime`.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeActorValueTests {
    /// `Resist Fire`, the non-primary value these cases move.
    private static let resistFire = ActorValueIndex.resistFire

    @discardableResult
    private func call(
        _ functionName: String,
        _ fixture: PapyrusNativeActorTests.Fixture,
        arguments: [PapyrusValue] = [],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", functionName, receiver: fixture.receiver,
            arguments: arguments, returnType: returnType
        ))
    }

    /// Every name in the vanilla table answers. A skill reads its documented
    /// floor and a resistance reads zero until something moves them.
    @Test func aNonPrimaryActorValueReadsItsBaseline() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("Sneak")], returnType: .float
        ) == .returned(.float(15)))
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(0)))
        #expect(call(
            "GetBaseActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(0)))
    }

    /// A resistance a script raises reads back through the same natives, and
    /// damage and restore move it without touching its base.
    @Test func aNonPrimaryActorValueTakesDamageAndRestores() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        let holder = ActorValueHolder(
            key: fixture.key,
            subject: .actor(base: FormID(PapyrusNativeActorTests.baseID))
        )
        fixture.values.setValue(at: Self.resistFire, to: 60, on: holder)
        #expect(call(
            "DamageActorValue", fixture,
            arguments: [.string("FireResist"), .float(25)], returnType: .none
        ) == .returned(.none))
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(35)))
        // The base is untouched by damage, which is what makes a restore exact.
        #expect(call(
            "GetBaseActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(60)))
        call(
            "RestoreActorValue", fixture,
            arguments: [.string("FireResist"), .float(100)], returnType: .none
        )
        // Restoring undoes damage and stops there rather than climbing above
        // the base.
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(60)))
    }

    private func isFailure(_ result: PapyrusNativeResult) -> Bool {
        if case .failed = result {
            return true
        }
        return false
    }

    // MARK: - The three writes

    /// `SetActorValue` "sets the base value ... Any modifiers are left intact"
    /// (<https://ck.uesp.net/wiki/SetActorValue_-_Actor>), for a primary as
    /// well as for a resistance — which is the whole reason it stayed
    /// unregistered until the primaries had a base override store.
    @Test func setActorValueWritesTheBaseAndLeavesModifiersIntact() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        let holder = ActorValueHolder(
            key: fixture.key,
            subject: .actor(base: FormID(PapyrusNativeActorTests.baseID))
        )
        fixture.values.addModifier(20, to: .temporary, at: Self.resistFire, on: holder)
        call(
            "SetActorValue", fixture,
            arguments: [.string("FireResist"), .float(40)], returnType: .none
        )
        #expect(call(
            "GetBaseActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(40)))
        // The temporary modifier survived the base write, so the current value
        // is the sum rather than the number asked for.
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("FireResist")], returnType: .float
        ) == .returned(.float(60)))

        call(
            "SetActorValue", fixture,
            arguments: [.string("Health"), .float(150)], returnType: .none
        )
        #expect(call(
            "GetBaseActorValue", fixture,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(150)))
        #expect(fixture.values.maximums(of: holder).health == 150)
    }

    /// `ModActorValue` "adjusts the maximum value for the AV, while
    /// DamageActorValue or RestoreActorValue only adjust the current value. For
    /// example, if an actor has 100 Health, ModActorValue by -10 will lower the
    /// health total to 90/90"
    /// (<https://ck.uesp.net/wiki/ModActorValue_-_Actor>).
    @Test func modActorValueMovesTheMaximumAndTheCurrentValueTogether() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        let holder = ActorValueHolder(
            key: fixture.key,
            subject: .actor(base: FormID(PapyrusNativeActorTests.baseID))
        )
        call(
            "ModActorValue", fixture,
            arguments: [.string("Health"), .float(-10)], returnType: .none
        )
        #expect(fixture.values.maximums(of: holder).health == 90)
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(90)))
        // The base is untouched: only the permanent modifier moved.
        #expect(call(
            "GetBaseActorValue", fixture,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(100)))
    }

    /// `ForceActorValue` "modifies the 'permanent modifier' ... If an actor has
    /// a base health of 125 and you force their health to 0, then the permanent
    /// modifier will be set to -125, and their current health will become 0"
    /// (<https://ck.uesp.net/wiki/ForceActorValue_-_Actor>). A health forced to
    /// zero is a death on the same call, exactly as a fatal blow is.
    @Test func forceActorValueEmptiesTheBarAndKills() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        call(
            "ForceActorValue", fixture,
            arguments: [.string("Health"), .float(0)], returnType: .none
        )
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("Health")], returnType: .float
        ) == .returned(.float(0)))
        #expect(call("IsDead", fixture, returnType: .boolean) == .returned(.boolean(true)))
    }

    /// The two failures every one of the three shares: a name no vanilla actor
    /// value carries, and an argument that is not a finite number.
    @Test func aWriteWithABadArgumentFailsWithAReason() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        for functionName in ["SetActorValue", "ModActorValue", "ForceActorValue"] {
            let unknown = call(
                functionName, fixture,
                arguments: [.string("Charisma"), .float(10)], returnType: .none
            )
            #expect(isFailure(unknown))
            let notANumber = call(
                functionName, fixture,
                arguments: [.string("Health"), .float(.nan)], returnType: .none
            )
            #expect(isFailure(notANumber))
        }
    }

    /// The five behaviour values take only a set call, and only one of their levels.
    @Test func behaviourValuesTakeOnlyTheirOwnLevels() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        for functionName in [
            "ForceActorValue", "ModActorValue", "DamageActorValue", "RestoreActorValue"
        ] {
            #expect(isFailure(call(
                functionName, fixture, arguments: [.string("Aggression"), .float(1)]
            )))
        }
        for illegal: Float in [-1, 1.5, 4] {
            #expect(isFailure(call(
                "SetActorValue", fixture, arguments: [.string("Aggression"), .float(illegal)]
            )))
        }
        let read = {
            call(
                "GetActorValue", fixture, arguments: [.string("Aggression")], returnType: .float
            )
        }
        #expect(read() == .returned(.float(0)))
        #expect(call(
            "SetActorValue", fixture, arguments: [.string("Aggression"), .float(3)]
        ) == .returned(.none))
        #expect(read() == .returned(.float(3)))
    }

    @Test func aRestoreLowersTheShoutRecoveryMultiplier() throws {
        let fixture = try PapyrusNativeActorTests.fixture()
        call(
            "RestoreActorValue", fixture, arguments: [.string("ShoutRecoveryMult"), .float(-0.25)]
        )
        #expect(call(
            "GetActorValue", fixture,
            arguments: [.string("ShoutRecoveryMult")], returnType: .float
        ) == .returned(.float(0.75)))
    }
}
