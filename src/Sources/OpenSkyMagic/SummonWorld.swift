// The world side of summoned and raised actors.
// See docs/skyrim/magic/archetypes.md#the-start-of-a-summon.

public import OpenSkyFormatsESM
public import OpenSkyMagicInterface
import simd

@MainActor
public protocol SummonWorld {
    /// Places a new actor of `base` where `aim` says, facing `caster`.
    func summonActor(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> ReferenceKey?
    /// Where `summonActor` would place it.
    func summonSpot(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> SIMD3<Float>?
    /// Shows the art of a portal. Returns its effect id, or nil when it draws nothing.
    func openSummonPortal(_ art: SummonPortalArt, at spot: SIMD3<Float>) -> Int?
    func summonPortalEvents(_ artID: Int) -> SummonPortalEvents
    func closeSummonPortal(_ artID: Int)
    /// Moves the animation of a portal's art on by `seconds`, as after a load.
    func skipSummonPortal(_ artID: Int, by seconds: Float)
    /// Keeps an open portal for a save, and forgets a closed one.
    func keepPortal(_ portal: KeptSummonPortal, isOpen: Bool)
    /// The portals a load brought back.
    func savedPortals() -> [KeptSummonPortal]
    /// Sends the summoned-start event. Nil while the actor's graph loads, false when it has
    /// no such event.
    func startSummonClip(of actor: ReferenceKey) -> Bool?
    /// Whether the graph took the event; nil until its next update.
    func tookSummonClip(_ actor: ReferenceKey) -> Bool?
    /// The effect of a summon ended while it lived: it dies with the health it has. False for
    /// a summon that is not loaded, which goes with no fade.
    func endSummon(_ key: ReferenceKey) -> Bool
    /// Raises the dead `corpse`. False when it is not dead.
    func reanimate(_ corpse: ReferenceKey, for caster: ReferenceKey) -> Bool
    /// A summon goes; a reanimated actor falls dead again. The bond in the save goes too.
    func releaseCommandedActor(_ actor: CommandedActor)
    /// Keeps the bond with the actor, for a save.
    func keepBond(_ bond: CommandedActor)
    /// The bonds a load brought back.
    func savedBonds() -> [CommandedActor]
    /// Puts an actor of a loaded bond back at its caster's side.
    func rejoin(_ bond: CommandedActor)
}

/// A session with no loaded world shows no portal and plays no clip.
extension SummonWorld {
    public func summonActor(_: FormID, at _: SummonAim, for _: ReferenceKey)
        -> ReferenceKey?
    {
        nil
    }

    public func summonSpot(_: FormID, at _: SummonAim, for _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    public func openSummonPortal(_: SummonPortalArt, at _: SIMD3<Float>) -> Int? {
        nil
    }

    public func summonPortalEvents(_: Int) -> SummonPortalEvents {
        SummonPortalEvents()
    }

    public func closeSummonPortal(_: Int) {}

    public func skipSummonPortal(_: Int, by _: Float) {}

    public func keepPortal(_: KeptSummonPortal, isOpen _: Bool) {}

    public func savedPortals() -> [KeptSummonPortal] {
        []
    }

    public func startSummonClip(of _: ReferenceKey) -> Bool? {
        false
    }

    public func tookSummonClip(_: ReferenceKey) -> Bool? {
        false
    }

    public func endSummon(_: ReferenceKey) -> Bool {
        true
    }

    public func reanimate(_: ReferenceKey, for _: ReferenceKey) -> Bool {
        false
    }

    public func releaseCommandedActor(_: CommandedActor) {}

    public func keepBond(_: CommandedActor) {}

    public func savedBonds() -> [CommandedActor] {
        []
    }

    public func rejoin(_: CommandedActor) {}
}
