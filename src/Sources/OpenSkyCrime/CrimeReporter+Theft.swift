// What `CrimeReporter` makes of a take: a stack, a loose item, or a horse. See
// docs/skyrim/crime/bounty.md.

public import OpenSkyCrimeInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData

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
            theftEvent((item, count), from: reference, by: actor, owner: verdict.owner)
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
        noteStolen(stack, owner: owner, by: actor)
        return record(theftEvent(stack, from: reference, by: actor, owner: owner))
    }

    @discardableResult
    public func reportPickUpTheft(
        of stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        owner: ReferenceOwner?,
        by actor: ReferenceKey
    ) -> CrimeOutcome {
        noteStolen(stack, owner: owner, by: actor)
        return record(
            theftEvent(stack, from: reference, by: actor, owner: owner),
            seenBy: stealthTest(owner: owner)
        )
    }

    /// Who sees a crime against `owner`'s things that asks the player's highest detection.
    func stealthTest(owner: ReferenceOwner?) -> StealthTestWitnesses {
        StealthTestWitnesses(seeing: runtime.witnesses) { [world] witness in
            owner.flatMap { world?.isUniqueOwner(witness, $0) } == true
        }
    }

    private func noteStolen(
        _ stack: (item: FormID, count: Int32), owner: ReferenceOwner?, by actor: ReferenceKey
    ) {
        if actor == .player, case let .faction(faction, _) = owner {
            runtime.recordStolen(stack.item, count: stack.count, from: faction)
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
        _ stack: (item: FormID, count: Int32),
        from reference: ReferenceKey,
        by actor: ReferenceKey,
        owner: ReferenceOwner?
    ) -> CrimeEvent {
        let (item, count) = stack
        let cell = world?.crimeCell(of: reference)
        let unitValue = world?.crimeItemValue(of: item) ?? 0
        var event = CrimeEvent(
            kind: .theft,
            perpetrator: actor,
            victim: owner.map(\.key),
            crimeFaction: world?.crimeFaction(in: cell),
            cell: cell,
            stolenValue: unitValue * Int64(max(0, count))
        )
        event.stolenCount = max(0, count)
        event.stolenItem = item
        return event
    }
}
