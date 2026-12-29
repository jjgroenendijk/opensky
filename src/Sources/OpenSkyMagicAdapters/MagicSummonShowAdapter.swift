// How a summon comes and goes in the loaded world: its portal, its arrival clip, its death,
// and the bond a save keeps (docs/skyrim/magic/archetypes.md#the-start-of-a-summon).

import OpenSkyActorPresentation
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagic
public import OpenSkyMagicInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldState
import simd

/// What `MagicSummonShowAdapter` reads from the session.
@MainActor
public protocol MagicSummonShowHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var worldState: any WorldStateStorePort { get }
}

@MainActor
struct MagicSummonShowAdapter {
    private static let clipStart = "summonStart"
    private static let placeActor = "PlaceActor"
    private static let endOfArt = "EndAnim"

    let game: any MagicSummonShowHost

    func openPortal(_ portal: SummonPortalArt, at spot: SIMD3<Float>) -> Int? {
        let effects = game.effectsWorld.effects
        guard let key = effects.records.resolve(portal.art, fromPlugin: portal.plugin)
        else { return nil }
        return effects.attach(key, to: .point(spot), cause: .spellHit, duration: nil)
    }

    func portalEvents(_ artID: Int) -> SummonPortalEvents {
        let effects = game.effectsWorld.effects
        return SummonPortalEvents(
            placesActor: effects.hasSent(Self.placeActor, fromEffect: artID),
            hasEnded: effects.hasSent(Self.endOfArt, fromEffect: artID)
        )
    }

    func keepPortal(_ portal: KeptSummonPortal, isOpen: Bool) {
        var state = game.worldState.component(ScriptedReferenceState.self, for: portal.holder)
            ?? ScriptedReferenceState()
        state.setPortal(portal, isOpen: isOpen)
        game.worldState.set(state, for: portal.holder)
    }

    var savedPortals: [KeptSummonPortal] {
        game.worldState.sortedDirtyKeys().flatMap { key in
            game.worldState.component(ScriptedReferenceState.self, for: key)?
                .portals(of: key) ?? []
        }
    }

    func startClip(of actor: ReferenceKey) -> Bool? {
        guard !game.actorGraphs.isStarting(actor) else { return nil }
        return game.actorGraphs.raise(Self.clipStart, on: actor)
    }

    func tookClip(_ actor: ReferenceKey) -> Bool? {
        game.actorGraphs.handled(Self.clipStart, on: actor)
    }

    /// It keeps its health, so its scripts can tell this death from a kill.
    func endSummon(_ key: ReferenceKey) -> Bool {
        game.combat.loop?.dismiss(key)
        guard game.actorWorld.combatActor(key: key) != nil else { return false }
        game.ragdoll.runtime?.noteZeroHealth(of: key, killer: nil)
        return true
    }

    func keepBond(_ bond: CommandedActor) {
        var state = game.worldState.component(ScriptedReferenceState.self, for: bond.actor)
            ?? ScriptedReferenceState()
        state.setBond(bond)
        game.worldState.set(state, for: bond.actor)
    }

    func clearBond(of actor: ReferenceKey) {
        guard var state = game.worldState.component(ScriptedReferenceState.self, for: actor)
        else { return }
        state.setBond(nil)
        game.worldState.set(state, for: actor)
    }

    var savedBonds: [CommandedActor] {
        game.worldState.sortedDirtyKeys().compactMap { key in
            game.worldState.component(ScriptedReferenceState.self, for: key)?.bond(of: key)
        }
    }
}

nonisolated extension ScriptedReferenceState {
    /// Half of a sequence number, small enough for a value to hold exactly.
    private static let sequenceStep: UInt64 = 1 << 24

    private static let axes = SIMD3<Float>.zero.indices

    /// A portal is kept under the sequence of its effect, one value for each axis.
    private static func portalName(_ axis: Int, _ sequence: UInt64) -> String {
        "summonportal\(axis).\(sequence)"
    }

    /// The open portals of the effects on `holder`.
    func portals(of holder: ReferenceKey) -> [KeptSummonPortal] {
        let prefix = "summonportal0."
        return values.keys.filter { $0.hasPrefix(prefix) }.sorted().compactMap { name in
            guard let sequence = UInt64(name.dropFirst(prefix.count)) else { return nil }
            let spot = Self.axes.compactMap { value(Self.portalName($0, sequence)) }
            guard spot.count == Self.axes.count else { return nil }
            return KeptSummonPortal(holder: holder, sequence: sequence, spot: SIMD3(spot))
        }
    }

    mutating func setPortal(_ portal: KeptSummonPortal, isOpen: Bool) {
        for axis in Self.axes {
            setValue(Self.portalName(axis, portal.sequence), isOpen ? portal.spot[axis] : nil)
        }
    }

    /// Who commands `actor`, and the effect that holds it.
    func bond(of actor: ReferenceKey) -> CommandedActor? {
        guard
            let caster = form(ScriptedStateName.commander),
            let holder = form(ScriptedStateName.commandHolder),
            let low = value(ScriptedStateName.commandEffectLow),
            let high = value(ScriptedStateName.commandEffectHigh),
            low >= 0, high >= 0
        else { return nil }
        return CommandedActor(
            actor: actor, caster: caster,
            kind: flag(ScriptedStateName.commandRaised) == true ? .reanimated : .summoned,
            holder: holder, sequence: UInt64(high) * Self.sequenceStep + UInt64(low)
        )
    }

    mutating func setBond(_ bond: CommandedActor?) {
        setForm(ScriptedStateName.commander, bond?.caster)
        setForm(ScriptedStateName.commandHolder, bond?.holder)
        setFlag(ScriptedStateName.commandRaised, bond.map { $0.kind == .reanimated })
        setValue(
            ScriptedStateName.commandEffectLow, bond.map { Float($0.sequence % Self.sequenceStep) }
        )
        setValue(
            ScriptedStateName.commandEffectHigh, bond.map { Float($0.sequence / Self.sequenceStep) }
        )
    }
}

extension MagicWorldAdapter {
    private var summonShow: MagicSummonShowAdapter {
        MagicSummonShowAdapter(game: summonShowHost)
    }

    public func summonSpot(_ base: FormID, at aim: SummonAim, for caster: ReferenceKey)
        -> SIMD3<Float>?
    {
        summonedActors.summonSpot(base, at: aim, for: caster)
    }

    public func openSummonPortal(_ art: SummonPortalArt, at spot: SIMD3<Float>) -> Int? {
        summonShow.openPortal(art, at: spot)
    }

    public func summonPortalEvents(_ artID: Int) -> SummonPortalEvents {
        summonShow.portalEvents(artID)
    }

    public func closeSummonPortal(_ artID: Int) {
        summonShowHost.effectsWorld.effects.endEffect(artID)
    }

    public func skipSummonPortal(_ artID: Int, by seconds: Float) {
        summonShowHost.effectsWorld.effects.skip(seconds, onEffect: artID)
    }

    public func keepPortal(_ portal: KeptSummonPortal, isOpen: Bool) {
        summonShow.keepPortal(portal, isOpen: isOpen)
    }

    public func savedPortals() -> [KeptSummonPortal] {
        summonShow.savedPortals
    }

    public func startSummonClip(of actor: ReferenceKey) -> Bool? {
        summonShow.startClip(of: actor)
    }

    public func tookSummonClip(_ actor: ReferenceKey) -> Bool? {
        summonShow.tookClip(actor)
    }

    public func endSummon(_ key: ReferenceKey) -> Bool {
        summonShow.endSummon(key)
    }

    public func releaseCommandedActor(_ actor: CommandedActor) {
        summonedActors.releaseCommandedActor(actor)
        // The whole state of a summon is already gone.
        if actor.kind == .reanimated {
            summonShow.clearBond(of: actor.actor)
        }
    }

    public func keepBond(_ bond: CommandedActor) {
        summonShow.keepBond(bond)
    }

    public func savedBonds() -> [CommandedActor] {
        summonShow.savedBonds
    }

    public func rejoin(_ bond: CommandedActor) {
        summonedActors.enlist(bond.actor, for: bond.caster, isRaised: bond.kind == .reanimated)
    }
}
