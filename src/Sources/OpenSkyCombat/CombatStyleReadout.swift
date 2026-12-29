// The combat readout's style lines: an actor's resolved CSTY and the settings its
// machine runs on, next to the base values. See docs/skyrim/combat/behavior.md.

import Foundation
public import OpenSkyCombatInterface

nonisolated struct CombatStyleReadout: Equatable, Sendable {
    let tuning: CombatStyleTuning?
    let base: CombatBehaviorSettings
}

nonisolated extension CombatStyleReadout {
    /// The game settings this actor's style picks, or that they are off.
    func gameSettingsText(_ combatAI: CombatAISettings, isOn: Bool) -> String {
        guard isOn else { return "Game combat settings: off (OpenSky's numbers)" }
        let settings = combatAI.applyingRanges(to: base, tuning: tuning)
        let flight = settings.flight
        return unsafe String(
            format: "Advance: walk inside %.0f u, arrive at %.0f u, weapon hold x%.2f"
                + "\nFlight: orbit %.0f u, air %.1f s, perch %.1f s (%.0f%%), ground %.1f s",
            settings.walkRadius, settings.backOffRadius, settings.weaponRangeHoldMult,
            flight.orbitDistance, flight.airSeconds,
            flight.perchSeconds, flight.perchChance * 100, flight.groundSeconds
        )
    }
}
