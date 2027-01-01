// What `CrimeReporter` makes of an assault. The victim's own crime faction charges it, unless a
// witness moves it. See docs/skyrim/crime/script-alarms.md#actorsendassaultalarm.

public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM

extension CrimeReporter {
    /// Reports the first blow against an actor that was not already hostile. The combat
    /// runtime knows both facts, so this records what it is told.
    @discardableResult
    public func reportAssault(
        on victim: ReferenceKey, by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        recordAssault(CrimeEvent(
            kind: .assault, perpetrator: actor, victim: victim,
            cell: world?.crimeCell(of: victim) ?? world?.crimeCell(of: actor)
        ), on: victim)
    }

    func recordAssault(_ event: CrimeEvent, on victim: ReferenceKey) -> CrimeOutcome {
        var event = event
        let party = world?.crimeParty(victim, for: .assault)
        // The favour test of a witness asks what the crime costs.
        event.crimeFaction = party?.crimeFaction ?? party?.ownersCrimeFaction
        let source = FavouredWitnesses(seeing: runtime.witnesses) { [world, event] in
            world?.ignoresCrime(event, witness: $0) == true
        }
        let charge = CrimeCharge(
            victim: party,
            witnesses: source.witnesses(of: event.perpetrator)
                .filter { world?.isHostile($0, toward: victim) != true }
                .compactMap { world?.crimeParty($0, for: .assault) }
        )
        event.crimeFaction = charge.faction
        event.witnessed = charge.isDetected
        return recordAsIs(event, seenBy: source)
    }
}
