@testable public import OpenSkyActorsInterface
@testable public import OpenSkyCombat
public import OpenSkyCombatInterface
@testable import OpenSkyFormatsCore
@testable public import OpenSkyFormatsESM
@testable public import OpenSkyGameData
@testable public import OpenSkyPhysics
@testable public import OpenSkyWorldState
import simd

@MainActor
public final class FakeRagdollWorld: RagdollWorldSeam {
    public var actor: RagdollActor?
    /// Which event names a graph is pretending to declare. Empty means no graph
    /// is attached, which is what routes a death down the fallback.
    public var declaredEvents: Set<String> = []
    public private(set) var raised: [String] = []
    public private(set) var writes: [(key: ReferenceKey, state: ActorDeathState)] = []
    public var states: [ReferenceKey: ActorDeathState] = [:]
    public var ragdollStepWorld = DynamicStepWorld()

    public init() {}

    public func ragdollActor(for key: ReferenceKey) -> RagdollActor? {
        actor?.key == key ? actor : nil
    }

    @discardableResult
    public func raiseRagdollEvent(_ name: String, on key: ReferenceKey) -> Bool {
        raised.append(name)
        return declaredEvents.contains(name)
    }

    /// A real store to mirror writes into, for a test whose *other* half reads
    /// the death latch back through `WorldStateStore` — the Papyrus `IsDead`
    /// native, above all. Nil for the ragdoll tests themselves, which only ever
    /// read `states` back.
    public var store: WorldStateStore?

    public func writeDeathState(
        _ state: ActorDeathState, for key: ReferenceKey, in cell: CellSceneLocation
    ) {
        states[key] = state
        writes.append((key: key, state: state))
        store?.set(state, for: key, in: cell)
    }

    /// The store answers when there is one, because a `Reset` clears the death there.
    public func deathState(of key: ReferenceKey) -> ActorDeathState? {
        guard let store else { return states[key] }
        return store.component(ActorDeathState.self, for: key)
    }

    /// Where the script events of a death go. Nil is a world with no VM.
    public var dyingEvents: ((ReferenceKey, ReferenceKey?) -> Int)?
    public var deathEvents: ((ReferenceKey, ReferenceKey?) -> Int)?
    public private(set) var manners: [DeathManner] = []
    public var hasUnloadedBodies = false

    @discardableResult
    public func beginDying(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Int {
        manners.append(manner)
        return dyingEvents?(key, killer) ?? 0
    }

    @discardableResult
    public func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int {
        deathEvents?(key, killer) ?? 0
    }

    public func hasLoadedBody(_: ReferenceKey) -> Bool {
        !hasUnloadedBodies
    }

    /// The plugin cell an unloaded actor answers with.
    public var unloadedHomes: [ReferenceKey: CellSceneLocation] = [:]

    public func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation? {
        unloadedHomes[key]
    }
}
