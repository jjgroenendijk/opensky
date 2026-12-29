// Who raises an alarm: by default every witness, and with a crime-faction check only
// those that belong to one.

@testable import OpenSkyCrime
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import Testing

@MainActor
struct CrimeAlarmWitnessTests {
    private static let witness = CrimeFixture.key(0x700)

    @Test func everyWitnessRaisesAnAlarmByDefault() {
        #expect(NoCrimeWitnesses().raisesAlarm(Self.witness))
        #expect(PerceptionCrimeWitnesses(
            perception: nil, isOffStealthMeter: { _ in false }
        ).raisesAlarm(Self.witness))
    }

    @Test func aWitnessWithoutACrimeFactionRaisesNone() {
        let witnesses = PerceptionCrimeWitnesses(
            perception: nil, hasCrimeFaction: { _ in false },
            isOffStealthMeter: { $0 == Self.witness }
        )
        #expect(witnesses.isOffStealthMeter(Self.witness))
        #expect(!witnesses.raisesAlarm(Self.witness))
        #expect(witnesses.witnesses(of: Self.witness).isEmpty)
    }

    /// Leaving out the player's friends changes no other answer.
    @Test func aFavouredSourceKeepsTheOtherAnswers() {
        let seeing = PerceptionCrimeWitnesses(
            perception: nil, hasCrimeFaction: { _ in false },
            isOffStealthMeter: { $0 == Self.witness }
        )
        let favoured = FavouredWitnesses(seeing: seeing) { _ in false }
        #expect(favoured.isOffStealthMeter(Self.witness))
        #expect(!favoured.isOffStealthMeter(.player))
        #expect(!favoured.raisesAlarm(Self.witness))
    }

    @Test func theHighestDetectionComesFromThePerceptionPass() {
        #expect(NoCrimeWitnesses().highestDetection(of: .player) == nil)
        let pass = OneValueDetection()
        let witnesses = PerceptionCrimeWitnesses(
            perception: pass, isOffStealthMeter: { _ in false }
        )
        withExtendedLifetime(pass) {
            #expect(witnesses.highestDetection(of: .player) == 40)
            #expect(witnesses.highestDetection(of: Self.witness) == nil)
        }
    }
}

/// Somebody detects the player at 40, and nobody else.
private final class OneValueDetection: DetectionObserving {
    func observersWitnessing(_: ReferenceKey) -> [ReferenceKey] {
        []
    }

    func highestDetection(of target: ReferenceKey) -> Float? {
        target == .player ? 40 : nil
    }
}
