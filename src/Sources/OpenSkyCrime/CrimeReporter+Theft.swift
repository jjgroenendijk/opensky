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
            theftEvent(
                [StolenStack(item: item, count: count)], from: reference, by: actor,
                owner: verdict.owner
            )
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
        record(theftEvent(
            [StolenStack(item: stack.item, count: stack.count)], from: reference, by: actor,
            owner: owner
        ))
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
        return record(event)
    }

    @discardableResult
    public func reportPickUpTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome {
        record(
            theftEvent(
                [StolenStack(item: stack.item, count: stack.count)], from: reference, by: actor,
                owner: owner
            ),
            seenBy: stealthTest(owner: owner)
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
        let cell = world?.crimeCell(of: horse)
        var event = CrimeEvent(
            kind: .theft, perpetrator: actor, victim: owner.map(\.key),
            crimeFaction: world?.crimeFaction(in: cell), cell: cell,
            stolenValue: Int64(runtime.settings.stolenHorseValue)
        )
        event.stolenCount = 1
        event.isHorseTheft = true
        return record(event)
    }

    private func theftEvent(
        _ stacks: [StolenStack],
        from reference: ReferenceKey,
        by actor: ReferenceKey,
        owner: ReferenceOwner?
    ) -> CrimeEvent {
        let cell = world?.crimeCell(of: reference)
        var event = CrimeEvent(
            kind: .theft,
            perpetrator: actor,
            victim: owner.map(\.key),
            crimeFaction: world?.crimeFaction(in: cell),
            cell: cell,
            stolenValue: stacks.reduce(0) { $0 + value(of: $1) }
        )
        event.stolenCount = stacks.reduce(0) { $0 + $1.count }
        event.stolenStacks = stacks
        return event
    }

    private func value(of stack: StolenStack) -> Int64 {
        (world?.crimeItemValue(of: stack.item) ?? 0) * Int64(stack.valuedCount)
    }
}
