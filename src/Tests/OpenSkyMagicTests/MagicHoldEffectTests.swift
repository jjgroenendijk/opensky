// The Telekinesis, Grab Actor, and Guide holds over synthetic MGEF records
// (docs/skyrim/physics/grab.md#magic-holds).

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct MagicHoldEffectTests {
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)
    private static let rival = ReferenceKey.plugin(name: "base.esm", objectID: 0x0901)
    private static let rock = ReferenceKey.plugin(name: "base.esm", objectID: 0x0A00)

    /// Raw archetypes are xEdit's `wbArchtypeEnum`.
    private enum Effect {
        static let telekinesis: UInt32 = 0x80
        static let otherTelekinesis: UInt32 = 0x81
        static let grab: UInt32 = 0x83
        static let guide: UInt32 = 0x84
        static let hazard: UInt32 = 0x85
    }

    private let world = FakeMagicWorld()

    private static func data(archetype: UInt32, item: UInt32 = 0) -> Data {
        ActiveEffectFixture.data(associatedItem: item, archetype: archetype)
    }

    private static var records: [Data] {
        [
            effect(Effect.telekinesis, "Telekinesis", data(archetype: 20)),
            effect(Effect.otherTelekinesis, "TelekinesisLeft", data(archetype: 20)),
            effect(Effect.grab, "Grab", data(archetype: 45)),
            effect(Effect.guide, "Guide", data(archetype: 25, item: Effect.hazard))
        ]
    }

    private static func effect(_ formID: UInt32, _ editorID: String, _ data: Data) -> Data {
        ActiveEffectFixture.magicEffect(
            formID: formID, editorID: editorID, name: editorID, data: data
        )
    }

    private func makeCoordinator() throws -> MagicCoordinator {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + Self.records
        )
        for key in [Self.victim, Self.rival] {
            world.holders[key] = ActorValueHolder(
                key: key, subject: .actor(base: FormID(0x0F01)), cell: nil
            )
        }
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        return MagicCoordinator(world: world, data: data)
    }

    private static func cast(
        _ formID: UInt32, on target: ReferenceKey, isDual: Bool = false,
        _ coordinator: MagicCoordinator
    ) {
        guard let holder = coordinator.world.actorValueHolder(for: target) else { return }
        _ = coordinator.withEffects { runtime in
            runtime.application = MagicApplicationContext(isDualCast: isDual)
            defer { runtime.application = MagicApplicationContext() }
            return runtime.apply(
                [MagicItemEffect(
                    effect: FormID(formID), magnitude: 10, area: 0, duration: 60,
                    conditions: ConditionList()
                )],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell, record: .plugin(name: "base.esm", objectID: 0x600)
                ),
                caster: .player,
                on: holder
            )
        }
    }

    private static func endEffects(of key: ReferenceKey, _ coordinator: MagicCoordinator) {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return }
        coordinator.withEffects { _ = $0.dispel(on: holder) { _ in true } }
    }

    private static func effects(on key: ReferenceKey, _ coordinator: MagicCoordinator) -> Int {
        guard let holder = coordinator.world.actorValueHolder(for: key) else { return 0 }
        return coordinator.effects?.active(on: holder).count ?? 0
    }

    private static let grabSound = MagicCommand.itemUseSound(FormID(0x0C01), actor: .player)
    private static let throwSound = MagicCommand.itemUseSound(FormID(0x0C02), actor: .player)

    private static func notices(_ commands: [MagicCommand]) -> Int {
        commands.count(where: {
            if case .notice = $0 {
                true
            } else {
                false
            }
        })
    }

    /// Aims the player along Y with `bodies` loose at `distance`.
    private func aim(at bodies: [ReferenceKey], distance: Float) {
        world.looseBodies = bodies
        world.aimRays[.player] = MagicAimRay(origin: .zero, direction: SIMD3(0, 1, 0))
        for key in bodies {
            world.heldBodies[key] = MagicHeldBody(
                position: SIMD3(0, distance, 0), velocity: .zero, mass: 2
            )
        }
    }

    @Test func telekinesisPullsInThenThrows() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock], distance: 60)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        let grabbed = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.playerGrabbedReference == Self.rock)
        #expect(grabbed.contains(.playerGrab(Self.rock, held: true)))
        #expect(grabbed.contains(Self.grabSound))
        #expect(world.pushes.last?.body == Self.rock)
        #expect(world.ignoredByRay == [Self.rock])

        Self.endEffects(of: .player, coordinator)
        let commands = coordinator.frameStep.takeCommands()
        #expect(commands.contains(.playerGrab(Self.rock, held: false)))
        #expect(commands.contains(Self.throwSound))
        #expect(coordinator.playerGrabbedReference == nil)
        #expect(world.thrownByPlayer == [Self.rock])
        #expect(world.pushes.last?.impulse == SIMD3(0, 2000, 0))
    }

    /// The spell ends while the object is still on its way in.
    @Test func anObjectOnItsWayInDrops() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock], distance: 900)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        world.heldBodies[Self.rock] = MagicHeldBody(
            position: SIMD3(0, 900, 0), velocity: SIMD3(0, -20, 0), mass: 2
        )
        Self.endEffects(of: .player, coordinator)
        #expect(world.pushes.last?.impulse == SIMD3(0, 40, 0))
        #expect(world.thrownByPlayer.isEmpty)
        #expect(!coordinator.frameStep.takeCommands().contains(Self.throwSound))
    }

    /// A renewal that starts a new effect first empties the caster's grip.
    @Test func aNewHoldLetsGoOfTheOldOne() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock], distance: 60)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        Self.cast(Effect.otherTelekinesis, on: .player, coordinator)
        #expect(Self.effects(on: .player, coordinator) == 1)
        #expect(coordinator.holds.count == 1)
        #expect(coordinator.playerGrabbedReference == Self.rock)
        #expect(world.emptiedHands == 2)
    }

    /// What the player holds by hand or by a spell refuses the next cast.
    @Test func whatThePlayerHoldsCounts() throws {
        let coordinator = try makeCoordinator()
        #expect(!coordinator.holdEffects.playerHoldsSomething)
        world.playerHandHolds = true
        #expect(coordinator.holdEffects.playerHoldsSomething)
        world.playerHandHolds = false
        aim(at: [Self.rock], distance: 60)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        #expect(coordinator.holdEffects.playerHoldsSomething)
    }

    /// The "complex" bit of the model gives an object the spring of an actor.
    @Test(arguments: [false, true])
    func theModelPicksTheSpring(isComplex: Bool) {
        var body = MagicHeldBody(position: .zero, velocity: .zero, mass: 2)
        body.isComplex = isComplex
        let spring = MagicHoldSpring.spring(for: body)
        #expect(spring.settings.objectDamping == (isComplex ? 0.7 : 0.95))
    }

    /// Only the first object lets the ray pass, and only it can lose the hold.
    @Test func aLostSecondObjectKeepsTheHold() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock, Self.rival], distance: 300)
        Self.cast(Effect.telekinesis, on: .player, isDual: true, coordinator)
        world.heldBodies[Self.rival] = nil
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(world.ignoredByRay == [Self.rock])
        #expect(coordinator.holds.count == 1)
        world.heldBodies[Self.rock]?.carriesPlayer = true
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.holds.isEmpty)
    }

    @Test func aPickThatFindsNothingEndsTheEffect() throws {
        let coordinator = try makeCoordinator()
        aim(at: [], distance: 0)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        #expect(Self.effects(on: .player, coordinator) == 0)
        #expect(coordinator.holds.isEmpty)
        #expect(!coordinator.frameStep.takeCommands().contains(Self.grabSound))
    }

    @Test func aLostObjectEndsTheEffectWithoutAThrow() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock], distance: 60)
        Self.cast(Effect.telekinesis, on: .player, coordinator)
        world.heldBodies[Self.rock] = nil
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(Self.effects(on: .player, coordinator) == 0)
        #expect(coordinator.playerGrabbedReference == nil)
        #expect(world.thrownByPlayer.isEmpty)
    }

    @Test func aDualCastThrowsEachObjectTwiceAsFast() throws {
        let coordinator = try makeCoordinator()
        aim(at: [Self.rock, Self.rival], distance: 60)
        Self.cast(Effect.telekinesis, on: .player, isDual: true, coordinator)
        let started = coordinator.frameStep.advanceEffects(delta: 0.1)
        Self.endEffects(of: .player, coordinator)
        #expect(world.thrownByPlayer == [Self.rock, Self.rival])
        #expect(world.pushes.suffix(2).map(\.impulse) == [SIMD3(0, 4000, 0), SIMD3(0, 4000, 0)])
        let commands = coordinator.frameStep.takeCommands()
        #expect(started.count(where: { $0 == Self.grabSound }) == 1)
        #expect(commands.count(where: { $0 == Self.throwSound }) == 2)
    }

    /// The actor on the aim ray hangs 120 units ahead, and every end throws it.
    @Test func grabActorHangsThenThrows() throws {
        let coordinator = try makeCoordinator()
        aim(at: [], distance: 0)
        world.aim = SpellAim(target: Self.victim, position: .zero, candidates: [])
        world.heldBodies[Self.victim] = MagicHeldBody(
            position: SIMD3(0, 100, 0), velocity: .zero, mass: 10
        )
        Self.cast(Effect.grab, on: .player, coordinator)
        #expect(world.hung == [Self.victim])
        #expect(coordinator.archetypeActions.isGrabbed(Self.victim))
        #expect(coordinator.archetypeActions.influence(of: Self.victim).isParalysed)

        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        let step = try #require(world.hungSteps.last)
        #expect(simd_distance(step, SIMD3(0, 18.6, 0)) < 0.01)

        Self.endEffects(of: .player, coordinator)
        #expect(!coordinator.archetypeActions.isGrabbed(Self.victim))
        #expect(world.actorThrows == [Self.victim])
    }

    @Test func anActorThatCannotHangEndsTheEffect() throws {
        let coordinator = try makeCoordinator()
        world.aim = SpellAim(target: Self.victim, position: .zero, candidates: [])
        world.hang = .refused
        Self.cast(Effect.grab, on: .player, coordinator)
        #expect(Self.effects(on: .player, coordinator) == 0)
        #expect(!coordinator.archetypeActions.isGrabbed(Self.victim))
        #expect(world.actorThrows.isEmpty)
    }

    /// An actor that is never knocked down is held on its feet, and nothing pulls it.
    @Test func anUprightActorIsNotSteered() throws {
        let coordinator = try makeCoordinator()
        aim(at: [], distance: 0)
        world.aim = SpellAim(target: Self.victim, position: .zero, candidates: [])
        world.hang = .upright
        Self.cast(Effect.grab, on: .player, coordinator)
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(coordinator.archetypeActions.isHeldUpright(Self.victim))
        #expect(world.hungSteps.isEmpty)
        Self.endEffects(of: .player, coordinator)
        #expect(world.actorThrows == [Self.victim])
    }

    @Test func guideWithoutAPathSaysSo() throws {
        let coordinator = try makeCoordinator()
        world.guide = .noPath
        Self.cast(Effect.guide, on: .player, coordinator)
        #expect(Self.notices(coordinator.frameStep.takeCommands()) == 1)
        #expect(world.placedHazards.isEmpty)
        #expect(Self.effects(on: .player, coordinator) == 0)
    }
}
