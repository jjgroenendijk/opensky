// `Reset` on an actor: what goes back to the first state, and where the actor stands after it.

import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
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
        actor.session.bridge.natives.actor.fadeOutBody = { _, seconds, end in
            #expect(seconds == BodyFades.seconds)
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
        actor.session.bridge.natives.actor.fadeOutBody = { _, _, _ in false }
        actor.kill()
        _ = actor.reset(to: actor.target)
        #expect(actor.transform?.position == Self.goal)
    }

    /// The walk of an NPC through a load door fades its body by the same two calls.
    @Test func theBridgeHandsAFadeToTheSession() throws {
        let actor = try Actor()
        let bridge = actor.session.bridge
        #expect(!bridge.fadeBodyOut(actor.key, seconds: 1) {})
        bridge.fadeBodyBackIn(actor.key)
        var faded: [Float] = []
        var turned: [ReferenceKey] = []
        bridge.natives.actor.fadeOutBody = { _, seconds, finish in
            faded.append(seconds)
            finish()
            return true
        }
        bridge.natives.actor.fadeBodyBackIn = { turned.append($0) }
        var isFinished = false
        #expect(bridge.fadeBodyOut(actor.key, seconds: 0.5) { isFinished = true })
        bridge.fadeBodyBackIn(actor.key)
        #expect(faded == [0.5])
        #expect(isFinished)
        #expect(turned == [actor.key])
    }

    /// Without a target a second `Reset` works at once, and the fade turns round.
    @Test func aResetWithoutATargetTurnsTheFadeRound() throws {
        let actor = try Actor()
        var turned: [ReferenceKey] = []
        actor.session.bridge.natives.actor.fadeOutBody = { _, _, _ in true }
        actor.session.bridge.natives.actor.fadeBodyBackIn = { turned.append($0) }
        actor.kill()
        _ = actor.reset(to: actor.target)
        #expect(turned.isEmpty)
        _ = actor.reset()
        #expect(turned == [actor.key])
        #expect(actor.component(ActorDeathState.self) == nil)
        #expect(actor.transform?.position == .zero)
    }

    /// The count of the dead loses the actor, so only a Unique base really loses a death.
    @Test func onlyAUniqueBaseLosesADeath() throws {
        let unique: [(isDead: Bool, change: Float?)] = [(true, nil), (false, -1)]
        for (isDead, change) in unique {
            #expect(try Self.deathCountChange(flags: .unique, isDead: isDead) == change)
        }
        #expect(try Self.deathCountChange(flags: [], isDead: true) == 1)
        #expect(try Self.deathCountChange(flags: [], isDead: false) == nil)
    }

    private static func deathCountChange(flags: ActorBase.Flags, isDead: Bool) throws -> Float? {
        let actor = try Actor()
        let menus = FakeMenuBridge()
        menus.flags = flags
        actor.session.bridge.ports.menus = menus
        if isDead {
            actor.kill()
        }
        _ = actor.reset()
        return actor.session.bridge.scriptedState(of: actor.key)
            .value(ScriptedStateName.deadCountChange)
    }

    /// `Resurrect` and a cell reset change the count as `Reset` does, with no lower limit.
    @Test func everyResurrectionCountsTheSameWay() throws {
        let actor = try Actor()
        let menus = FakeMenuBridge()
        menus.flags = .unique
        let bridge = actor.session.bridge
        bridge.ports.menus = menus
        let values = FixedActorValues(store: actor.session.worldState)
        bridge.natives.actor.actorValueRuntime = { values }
        func change() -> Float? {
            bridge.scriptedState(of: actor.key).value(ScriptedStateName.deadCountChange)
        }
        actor.kill()
        #expect(bridge.resurrectActor(actor.key))
        #expect(change() == nil)
        #expect(bridge.resurrectActor(actor.key))
        #expect(change() == -1)
        bridge.countResurrection(of: actor.key, wasDead: false)
        #expect(change() == -2)
        bridge.countResurrection(of: actor.key, wasDead: true)
        #expect(change() == -2)
        menus.flags = []
        bridge.countResurrection(of: actor.key, wasDead: true)
        #expect(change() == -1)
    }

    /// A raised actor can be killed by anyone, until a script's `Resurrect` gives it a new life.
    @Test func aRaisedActorIsNeitherEssentialNorProtected() throws {
        let actor = try Actor()
        let menus = FakeMenuBridge()
        menus.flags = [.essential, .protected, .unique]
        let bridge = actor.session.bridge
        bridge.ports.menus = menus
        let values = FixedActorValues(store: actor.session.worldState)
        bridge.natives.actor.actorValueRuntime = { values }
        bridge.updateScriptedState(of: actor.key) {
            $0.setFlag(ScriptedStateName.deathHandled, true)
        }
        #expect(bridge.actorFlags(of: actor.key) == .unique)
        #expect(bridge.resurrectActor(actor.key))
        #expect(bridge.actorFlags(of: actor.key) == [.essential, .protected, .unique])
    }

    @Test func aStartsDeadActorChangesNoDeathCount() throws {
        let actor = try Actor(startsDead: true)
        let menus = FakeMenuBridge()
        menus.flags = .unique
        actor.session.bridge.ports.menus = menus
        actor.kill()
        _ = actor.reset()
        let state = actor.session.bridge.scriptedState(of: actor.key)
        #expect(state.value(ScriptedStateName.deadCountChange) == nil)
    }

    @Test func anAshPileIsDisabledAndEnabledWithItsActor() throws {
        let actor = try Actor()
        let store = actor.session.worldState
        let pile = ReferenceKey.generated(7)
        actor.session.bridge.updateScriptedState(of: actor.key) { $0.setForm("ashPile", pile) }
        for (function, state) in [
            ("Disable", ReferenceEnableState.disabled), ("Enable", .enabled)
        ] {
            _ = actor.registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", function,
                receiver: actor.session.world.objectHandle(for: actor.key),
                arguments: [.boolean(false)]
            ))
            #expect(store.component(ReferenceEnableState.self, for: actor.key) == state)
            #expect(store.component(ReferenceEnableState.self, for: pile) == state)
        }
    }
}

@MainActor
struct BodyFadesTests {
    private static let body = ReferenceKey.generated(1)
    private static let other = ReferenceKey.generated(2)

    private static func run(
        _ fades: inout BodyFades, by delta: Float, loaded: Set<ReferenceKey> = [body, other]
    ) {
        for end in fades.advance(by: delta, isLoaded: { loaded.contains($0) }) {
            end()
        }
    }

    @Test func aBodyMovesInTheUpdateAfterItIsGoneAndFadesIn() {
        var ends = 0
        var fades = BodyFades()
        fades.fadeOut(Self.body, opacity: 1) { ends += 1 }
        Self.run(&fades, by: 0.25)
        #expect(fades.amounts == [Self.body: 0.5])
        Self.run(&fades, by: 0.25)
        #expect(fades.amounts == [Self.body: 1])
        #expect(ends == 0)
        Self.run(&fades, by: 0.25)
        #expect(ends == 1)
        #expect(fades.amounts == [Self.body: 1])
        // The new body is not built yet.
        Self.run(&fades, by: 0.25, loaded: [])
        #expect(fades.amounts == [Self.body: 1])
        Self.run(&fades, by: 0.25)
        #expect(fades.amounts == [Self.body: 0.5])
        Self.run(&fades, by: 0.25)
        Self.run(&fades, by: 0.25)
        #expect(fades.isEmpty)
        #expect(ends == 1)
    }

    /// A summoned creature that goes through a load door takes 3 seconds each way.
    @Test func aFadeKeepsItsOwnLengthBothWays() {
        var ends = 0
        var fades = BodyFades()
        fades.fadeOut(Self.body, opacity: 1, seconds: 3) { ends += 1 }
        Self.run(&fades, by: 1.5)
        #expect(fades.amounts == [Self.body: 0.5])
        Self.run(&fades, by: 1.5)
        Self.run(&fades, by: 1.5)
        #expect(ends == 1)
        Self.run(&fades, by: 1.5)
        #expect(fades.amounts == [Self.body: 0.5])
        Self.run(&fades, by: 1.5)
        Self.run(&fades, by: 0)
        #expect(fades.isEmpty)
    }

    @Test func aBodyThatUnloadsEndsAtOnce() {
        var ended: [ReferenceKey] = []
        var fades = BodyFades()
        for body in [Self.body, Self.other] {
            fades.fadeOut(body, opacity: 1) { ended.append(body) }
        }
        Self.run(&fades, by: 0.25, loaded: [Self.body])
        #expect(ended == [Self.other])
        #expect(fades.amounts == [Self.body: 0.5])
    }

    @Test func aFadeStartsAtThePresentOpacityAndCanTurnRound() {
        var ends: [Int] = []
        var fades = BodyFades()
        fades.fadeOut(Self.body, opacity: 0.5) { ends.append(1) }
        #expect(fades.amounts == [Self.body: 0.5])
        Self.run(&fades, by: 0.25)
        #expect(fades.amounts == [Self.body: 0.75])
        // A second target changes only the end.
        fades.fadeOut(Self.body, opacity: 1) { ends.append(2) }
        #expect(fades.amounts == [Self.body: 0.75])
        fades.fadeBackIn(Self.body)
        #expect(fades.amounts == [Self.body: 0.75])
        Self.run(&fades, by: 0.5)
        #expect(fades.amounts == [Self.body: 0])
        #expect(ends.isEmpty)
        fades.fadeBackIn(Self.other)
        #expect(fades.amounts[Self.other] == nil)
    }
}
