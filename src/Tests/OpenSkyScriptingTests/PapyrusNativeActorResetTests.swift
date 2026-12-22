// `Reset` on an actor: what goes back to the first state, and where the actor stands after it.

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeActorResetTests {
    private static let farCell = CellSceneLocation.interior(FormID(0x700))
    private static let moved = SIMD3<Float>(500, 600, 70)
    private static let goal = SIMD3<Float>(10, 20, 30)

    @MainActor
    private struct Actor {
        let trapWorld = FakeTrapWorld()
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let key: ReferenceKey
        let target: ReferenceKey

        /// `home` is the editor cell; the actor stands in the fixture's loaded cell.
        init(
            home: CellSceneLocation = PapyrusWorldFixture.cell,
            isPersistent: Bool = false, startsDead: Bool = false
        ) throws {
            var entry = try PapyrusWorldFixture.actorEntry(
                objectID: 0x900, base: 0x50, scripts: [.init("Bandit", properties: [])],
                isPersistent: isPersistent
            )
            if startsDead, var placed = entry.placedActor {
                placed.startsDead = true
                entry = RuntimeReferenceEntry(
                    key: entry.key, formID: entry.formID, isPersistent: isPersistent,
                    record: .actor(placed)
                )
            }
            let other = try PapyrusWorldFixture.actorEntry(
                objectID: 0x901, base: 0x50, scripts: [.init("Bandit", properties: [])]
            )
            session = PapyrusWorldFixture.session(
                objects: [PapyrusWorldFixture.eventScript("Bandit", events: [])],
                entries: [entry, other]
            )
            session.references.pluginPlacements[entry.key] = PluginPlacement(
                entry: entry, home: home
            )
            session.bridge.ports.trapWorld = trapWorld
            registry = PapyrusWorldFixture.registry(for: session)
            key = entry.key
            target = other.key
            place(key, at: PapyrusNativeActorResetTests.moved, heading: 1)
            place(target, at: PapyrusNativeActorResetTests.goal, heading: 2)
        }

        func place(_ key: ReferenceKey, at position: SIMD3<Float>, heading: Float) {
            session.worldState.set(
                ReferenceTransformOverride(
                    position: position, rotation: SIMD3(0, 0, heading), scale: 1
                ),
                for: key
            )
        }

        func reset(to target: ReferenceKey? = nil) -> PapyrusNativeResult {
            registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", "Reset", receiver: session.world.objectHandle(for: key),
                arguments: [target.map { .object(session.world.objectHandle(for: $0)) } ?? .none]
            ))
        }

        func kill() {
            session.worldState.set(
                ActorDeathState(
                    isDead: true,
                    restingTransform: ReferenceTransformOverride(position: .zero, rotation: .zero),
                    severedNode: "Neck"
                ),
                for: key
            )
        }

        func component<Value: WorldStateComponent>(_ type: Value.Type) -> Value? {
            session.worldState.component(type, for: key)
        }

        var transform: ReferenceTransformOverride? {
            component(ReferenceTransformOverride.self)
        }
    }

    private static let loot = ReferenceInventoryState(
        stacks: [InventoryStack(item: FormID(0x60), count: 3)]
    )

    @Test func aDeadActorRisesAtItsEditorPlaceWithItsFirstInventory() throws {
        let actor = try Actor()
        actor.kill()
        actor.session.worldState.set(Self.loot, for: actor.key)
        #expect(actor.reset() == .returned(.none))
        #expect(actor.component(ActorDeathState.self) == nil)
        #expect(actor.component(ReferenceInventoryState.self) == nil)
        #expect(actor.transform?.position == .zero)
        #expect(actor.transform?.rotation == .zero)
        #expect(actor.trapWorld.resets.isEmpty)
    }

    @Test func onlyAPersistentActorGoesBackToAnUnloadedCell() throws {
        let stays = try Actor(home: Self.farCell)
        _ = stays.reset()
        #expect(stays.transform?.position == Self.moved)

        let returns = try Actor(home: Self.farCell, isPersistent: true)
        returns.session.worldState.set(
            ReferenceRelocation(location: PapyrusWorldFixture.cell, worldspace: nil),
            for: returns.key
        )
        _ = returns.reset()
        #expect(returns.transform?.position == .zero)
        #expect(returns.component(ReferenceRelocation.self) == nil)
    }

    /// The rotation stays, and so does the cell of a living actor.
    @Test func aTargetGivesOnlyItsPosition() throws {
        let actor = try Actor()
        #expect(actor.reset(to: actor.target) == .returned(.none))
        #expect(actor.transform?.position == Self.goal)
        #expect(actor.transform?.rotation.z == 1)
        #expect(actor.component(ReferenceRelocation.self) == nil)
    }

    @Test func anActorPlacedDeadKeepsItsInventoryAndOnlyMoves() throws {
        let actor = try Actor(startsDead: true)
        actor.kill()
        actor.session.worldState.set(Self.loot, for: actor.key)
        _ = actor.reset()
        let death = try #require(actor.component(ActorDeathState.self))
        #expect(death.isDead)
        #expect(death.restingTransform == nil)
        #expect(actor.component(ReferenceInventoryState.self)?.stacks == Self.loot.stacks)
        #expect(actor.transform?.position == .zero)
    }

    @Test func theCrimesGoAndTheAshPileKeepsItsLink() throws {
        let actor = try Actor()
        var forgotten: [ReferenceKey] = []
        let bridge = actor.session.bridge
        bridge.natives.actor.forgetCrimes = { forgotten.append($0) }
        let pile = ReferenceKey.generated(7)
        bridge.updateScriptedState(of: actor.key) { $0.setForm("ashPile", pile) }
        bridge.updateScriptedState(of: pile) { $0.setForm("ashPileOwner", actor.key) }
        _ = actor.reset()
        #expect(forgotten == [actor.key])
        #expect(bridge.scriptedState(of: actor.key).form("ashPile") == pile)
        #expect(bridge.ashPileOwner(of: pile) == actor.key)
        // Only a cell reset takes the pile away.
        bridge.removeAshPile(of: actor.key)
        let store = actor.session.worldState
        #expect(bridge.scriptedState(of: actor.key).form("ashPile") == nil)
        #expect(bridge.ashPileOwner(of: pile) == nil)
        #expect(store.component(ReferenceDeletionState.self, for: pile) == .deleted)
        #expect(store.component(ReferenceEnableState.self, for: pile) == .disabled)
    }

    /// Potions and timed enchantments go; abilities and worn enchantments stay.
    @Test func timedEffectsAreDispelled() throws {
        let actor = try Actor()
        var dispels: ((ActiveEffect) -> Bool)?
        actor.session.bridge.natives.magic.dispelEffects = { _, predicate in
            dispels = predicate
            return 0
        }
        _ = actor.reset()
        let predicate = try #require(dispels)
        #expect(predicate(Self.effect(.potion)))
        #expect(predicate(Self.effect(.enchantment)))
        #expect(!predicate(Self.effect(.enchantment, mode: .constant)))
        #expect(!predicate(Self.effect(.ability, mode: .constant)))
        #expect(!predicate(Self.effect(.perk)))
    }

    private static func effect(
        _ kind: ActiveEffectSourceKind, mode: ActiveEffectMode = .modifier
    ) -> ActiveEffect {
        ActiveEffect(
            sequence: 1, source: ActiveEffectSource(kind: kind, record: .generated(1)),
            effect: .generated(2), mode: mode, isDetrimental: false, duration: 10, values: []
        )
    }
}

/// A dead body that goes to a target.
extension PapyrusNativeActorResetTests {
    @Test func aLoadedBodyFadesOutBeforeItMovesToATarget() throws {
        let actor = try Actor()
        var finish: (() -> Void)?
        actor.session.bridge.natives.actor.fadeOutBody = { _, end in
            finish = end
            return true
        }
        // A living actor moves at once.
        _ = actor.reset(to: actor.target)
        #expect(finish == nil)
        actor.place(actor.key, at: Self.moved, heading: 1)
        actor.kill()
        #expect(actor.reset(to: actor.target) == .returned(.none))
        #expect(actor.transform?.position == Self.moved)
        #expect(actor.component(ActorDeathState.self)?.isDead == true)
        let end = try #require(finish)
        end()
        #expect(actor.transform?.position == Self.goal)
        #expect(actor.component(ActorDeathState.self) == nil)
    }

    @Test func aBodyThatIsNotLoadedMovesAtOnce() throws {
        let actor = try Actor()
        actor.session.bridge.natives.actor.fadeOutBody = { _, _ in false }
        actor.kill()
        _ = actor.reset(to: actor.target)
        #expect(actor.transform?.position == Self.goal)
    }

    @Test func aFadeEndsAfterItsTimeOrWhenTheBodyUnloads() {
        let bodies = [ReferenceKey.generated(1), .generated(2)]
        var ended: [ReferenceKey] = []
        var fades = BodyFadeOuts()
        for body in bodies {
            fades.start(body) { ended.append(body) }
        }
        for end in fades.advance(by: 0.25, isLoaded: { $0 == bodies[0] }) {
            end()
        }
        #expect(ended == [bodies[1]])
        #expect(fades.amounts == [bodies[0]: 0.5])
        for end in fades.advance(by: 0.25, isLoaded: { _ in true }) {
            end()
        }
        #expect(ended == [bodies[1], bodies[0]])
        #expect(fades.isEmpty)
    }
}
