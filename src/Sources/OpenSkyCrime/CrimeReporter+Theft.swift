// What `CrimeReporter` makes of a take: a stack, a loose item, or a horse. See
// docs/skyrim/crime/bounty.md.

public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
import OpenSkyGameData

extension CrimeReporter {
    /// What taking `count` of `item` out of `reference` would cost if somebody
    /// saw it, before it is taken. Zero when the take would not be theft.
    ///
    /// Quoted through `CrimeRuntime.quote`, so the same faction flags that would
    /// refuse the charge refuse the quote: a readout must not promise a bounty the
    /// take will not accrue.
    public func theftBounty(
        of item: FormID,
        count: Int32,
        from reference: ReferenceKey,
        by actor: ReferenceKey = .player
    ) -> Int32 {
        let verdict = verdict(on: reference, item: item, by: actor)
        guard verdict.isTheft else { return 0 }
        return runtime.quote(
            charged(theftEvent(
                [StolenStack(item: item, count: count)], from: reference, by: actor,
                owner: verdict.owner
            ), owner: verdict.owner, seenBy: nil)
        )
    }

    /// Reports taking `count` of `item` out of `reference`, whose owner is
    /// `owner`.
    ///
    /// The owner is passed in rather than looked up again because the caller
    /// has just asked for the verdict and acted on it; resolving it twice is
    /// two chances for the world to have moved in between.
    @discardableResult
    public func reportTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome {
        recordTheft(theftEvent(
            [StolenStack(item: stack.item, count: stack.count)], from: reference, by: actor,
            owner: owner
        ), owner: owner)
    }

    @discardableResult
    public func reportContainerTheft(
        of stacks: [StolenStack],
        from container: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome {
        // Each take adds at least 1 (docs/skyrim/crime/bounty.md#what-is-a-theft).
        var event = theftEvent(stacks, from: container, by: actor, owner: owner)
        event.stolenValue = stacks.reduce(0) { $0 + max(1, value(of: $1)) }
        return recordTheft(event, owner: owner, isContainer: true)
    }

    @discardableResult
    public func reportPickUpTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome {
        recordTheft(
            theftEvent(
                [StolenStack(item: stack.item, count: stack.count)], from: reference, by: actor,
                owner: owner
            ),
            owner: owner, seenBy: stealthTest(owner: owner)
        )
    }

    /// Who sees a crime against `owner`'s things that asks the player's highest detection.
    func stealthTest(owner: ReferenceOwner?) -> StealthTestWitnesses {
        StealthTestWitnesses(seeing: runtime.witnesses) { [world] witness in
            owner.flatMap { world?.isUniqueOwner(witness, $0) } == true
        }
    }

    /// Reports riding `horse`, which `owner` owns: a theft of `iCrimeGoldStealHorse`.
    @discardableResult
    public func reportHorseTheft(
        of horse: ReferenceKey, owner: ReferenceOwner?, by actor: ReferenceKey = .player
    ) -> CrimeOutcome {
        recordTheft(horseTheftEvent(of: horse, owner: owner, by: actor), owner: owner)
    }

    private func horseTheftEvent(
        of horse: ReferenceKey, owner: ReferenceOwner?, by actor: ReferenceKey
    ) -> CrimeEvent {
        let cell = world?.crimeCell(of: horse)
        var event = CrimeEvent(
            kind: .theft, perpetrator: actor, victim: owner.map(\.key), cell: cell,
            stolenValue: Int64(runtime.settings.stolenHorseValue)
        )
        event.stolenCount = 1
        event.isHorseTheft = true
        return event
    }

    private func theftEvent(
        _ stacks: [StolenStack],
        from reference: ReferenceKey,
        by actor: ReferenceKey,
        owner: ReferenceOwner?
    ) -> CrimeEvent {
        var event = CrimeEvent(
            kind: .theft,
            perpetrator: actor,
            victim: owner.map(\.key),
            cell: world?.crimeCell(of: reference),
            stolenValue: stacks.reduce(0) { $0 + value(of: $1) }
        )
        event.stolenCount = stacks.reduce(0) { $0 + $1.count }
        event.stolenStacks = stacks
        return event
    }

    /// A theft that a script reports. A whole stack is worth at least 1.
    func reportScriptedTheft(
        of object: AlarmedObject, by actor: ReferenceKey
    ) -> CrimeOutcome {
        let owner = world?.crimeOwner(of: object.reference)
        var event: CrimeEvent
        if let stack = object.stack {
            event = theftEvent([stack], from: object.reference, by: actor, owner: owner)
            event.stolenValue = max(1, event.stolenValue)
        } else {
            event = horseTheftEvent(of: object.reference, owner: owner, by: actor)
        }
        event.isScripted = true
        return recordTheft(event, owner: owner)
    }

    private func recordTheft(
        _ event: CrimeEvent, owner: ReferenceOwner?, isContainer: Bool = false,
        seenBy seeing: (any CrimeWitnessSource)? = nil
    ) -> CrimeOutcome {
        let source = FavouredWitnesses(seeing: seeing ?? runtime.witnesses) { [world] in
            world?.ignoresCrime(event, witness: $0) == true
        }
        return recordAsIs(
            charged(event, owner: owner, isContainer: isContainer, seenBy: source),
            seenBy: source
        )
    }

    /// The theft with the faction that charges it, and whether anyone who matters detects it.
    private func charged(
        _ event: CrimeEvent, owner: ReferenceOwner?, isContainer: Bool = false,
        seenBy source: (any CrimeWitnessSource)?
    ) -> CrimeEvent {
        // Any other weight is 0 or more, so it never turns a detection down.
        let isLight = isContainer
            || event.stolenStacks.first.map { world?.isAmmunition($0.item) == true } == true
        let level = (runtime.witnesses.highestDetection(of: event.perpetrator) ?? -1000)
            - (isLight ? 1 : 0)
        let charge = CrimeCharge(
            victim: owner.flatMap {
                world?.theftVictim(of: event, owner: $0, ownersCount: level > 0)
            },
            witnesses: source?.witnesses(of: event.perpetrator)
                .compactMap { world?.crimeParty($0, for: .theft) } ?? []
        )
        var charged = event
        charged.crimeFaction = charge.faction
        charged.witnessed = charge.isDetected
        charged.placeFaction = event.cell.flatMap { world?.crimeFaction(in: $0) }
        return charged
    }

    private func value(of stack: StolenStack) -> Int64 {
        (world?.crimeItemValue(of: stack.item) ?? 0) * Int64(stack.valuedCount)
    }
}
