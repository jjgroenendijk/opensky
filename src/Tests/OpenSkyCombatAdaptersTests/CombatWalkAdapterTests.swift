// The walks of a fighter, the objects that arrows stick in, and small reads of the combat
// world, over fakes of the session's ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatWalkAdapterTests {
    private static let foe = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x20)
    private static let chair = FormID(0x201)
    private static let chairKey = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x201)

    private let host = CombatHost()
    private var adapter: CombatWorldAdapter {
        CombatWorldAdapter(game: host)
    }

    private static var chairEntry: RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: chairKey, formID: chair, isPersistent: false,
            record: .reference(PlacedReference(
                spawn: ReferenceSpawnState(
                    base: FormID(0x100), location: .interior(FormID(1)),
                    placement: PlacedReference.Placement(
                        position: SIMD3(100, 0, 0), rotation: .zero
                    ),
                    count: 1
                ),
                formID: chair
            ))
        )
    }

    // MARK: - Walks

    @Test func aWalkCarriesItsRulesToTheMover() throws {
        let actors = host.fakeStreamer.actors
        actors.moveActorResult = .started
        var walk = CombatWalk(to: .one)
        walk.tolerance = 32
        walk.searchLimit = 900
        walk.avoids = [CombatWalk.Zone(centre: .zero, radius: 80, cost: 3)]
        #expect(adapter.movement.walkActor(Self.foe, walk))
        let request = try #require(actors.moveActorCalls.last)
        #expect(request.isCombat)
        #expect(request.endTolerance == 32)
        #expect(request.limits.zones.map(\.cost) == [3])
        #expect(request.limits.combat.searchLimit == 900)
        walk.pace = .sprint
        #expect(adapter.movement.walkActor(Self.foe, walk))
        #expect(actors.moveActorCalls.last?.gait == .sprint)
    }

    @Test(arguments: [
        (NavigationStraightWay.free, CombatStraightWay.free),
        (.stopped(at: .one), .stopped(at: .one)), (.refused, .refused)
    ])
    func aStraightWayIsAsked(_ way: NavigationStraightWay, _ expected: CombatStraightWay) {
        host.fakeStreamer.actors.npcStraightWayResult = way
        #expect(adapter.movement.straightWay(from: .zero, to: .one, radius: 20) == expected)
    }

    @Test func aFighterAsksForSpotsAndFaces() {
        let actors = host.fakeStreamer.actors
        actors.npcFirstReachedResult = 0
        actors.npcFirstSpotResult = .one
        #expect(adapter.movement.firstReached(of: Self.foe, among: [.one]) == 0)
        let search = CombatSpotSearch(leastDistance: 100, target: .zero, searchLimit: 700)
        #expect(adapter.movement.spot(for: Self.foe, search) { _ in true } == .one)
        #expect(actors.npcFirstSpotCalls.first?.search.rules.searchLimit == 700)
        adapter.movement.faceWalk(of: Self.foe, on: .one)
        #expect(actors.faceNPCWalkCalls.map(\.point) == [.one])
        #expect(adapter.movement.movesSideways(Self.foe), "no movement type")
        #expect(!adapter.movement.isSceneComplex)
    }

    @Test func aPickupAsksForTheLengthOfItsWalk() {
        host.fakeStreamer.actors.npcCombatPathLengthResult = 250
        #expect(adapter.pickups.walkLength(of: Self.foe, CombatWalk(to: .one)) == 250)
        #expect(adapter.pickups.staff(FormID(0x71), of: Self.foe) == nil)
        host.fakeActorWorld.actorValueHolderResult = .player
        #expect(adapter.pickups.staff(FormID(0x71), of: Self.foe) == nil)
        #expect(host.fakeMagic.npcSources.staffCalls.map(\.item) == [FormID(0x71)])
    }

    // MARK: - Stuck arrows

    @Test func anArrowFollowsWhatItSitsIn() throws {
        let pose = MatrixMath.placement(position: .one, rotation: .zero, scale: 1)
        let collision = host.fakeStreamer.collision
        collision.movingPartResult = 2
        #expect(adapter.motion.arrowHostPart(of: Self.chair, near: .zero) == 2)
        #expect(adapter.motion.arrowHostPose(of: Self.chair, part: nil) == nil)

        let entry = Self.chairEntry
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        let stored = try #require(adapter.motion.arrowHostPose(of: Self.chair, part: nil))
        #expect(stored.columns.3.x == 100)
        collision.movingPoseResult = pose
        #expect(adapter.motion.arrowHostPose(of: Self.chair, part: 2) == pose)

        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.destroyed: true]
        )
        host.fakeScripts.bridge = bridge
        #expect(adapter.motion.arrowHostPose(of: Self.chair, part: 2) == nil)
    }

    @Test func aCarriedArrowIsDrawnAndThenSettled() {
        let session = FakeGameSessionPort()
        session.instancePoses = RenderInstancePoses()
        host.gameSession = session
        host.fakeStreamer.referenceEntryKeyResult = Self.chairEntry
        let place = PlacedReference.Placement(position: .one, rotation: .zero)
        adapter.motion.poseStuckArrows([Self.chairKey: place])
        #expect(session.instancePoses.carriedArrowPoses.keys.map(\.self) == [Self.chair.rawValue])
        adapter.motion.settleStuckArrow(Self.chairKey, at: place)
        #expect(host.fakeWorldState.setCalls.isEmpty)
        host.fakeStreamer.cellLocationResult = .interior(FormID(1))
        adapter.motion.settleStuckArrow(Self.chairKey, at: place)
        #expect(host.fakeWorldState.setCalls.count == 1)
    }

    @Test func aThrownArrowWaitsForItsBody() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        #expect(adapter.motion.throwSpawned(Self.chairKey, velocity: .one) == .waiting)
        host.fakeStreamer.referenceEntryKeyResult = Self.chairEntry
        #expect(adapter.motion.throwSpawned(Self.chairKey, velocity: .one) == .bodiless)
    }

    // MARK: - Small reads

    @Test func theWorldForwardsItsSmallReads() {
        let query = ShapeSweepQuery.sphere(
            center: .zero, radius: 0.5, direction: SIMD3(1, 0, 0), maximumDistance: 10
        )
        #expect(adapter.sweep(query, meeting: [1]) == nil)
        #expect(adapter.playerLockedTarget == nil)
        host.fakeMountWorld.riderLockedTarget = Self.foe
        #expect(adapter.playerLockedTarget == Self.foe)
        let touch = RuneTouch(from: .zero, to: .one)
        adapter.reporter.touchRunes(touch)
        #expect(host.fakeMagic.touchRunesCalls == [touch])
    }

    @Test func anEffectIsAskedOfTheMagicPort() {
        let effect = ResolvedSpellEffect(
            item: MagicItemEffect(
                effect: FormID(0x10), magnitude: 1, area: 0, duration: 0,
                conditions: ConditionList()
            ),
            effect: nil, cost: 0
        )
        #expect(!adapter.magic.allows(effect, on: Self.foe, by: .player))
        host.fakeActorWorld.actorValueHolderResult = .player
        host.fakeMagic.npcSources.holdsEffectOnByResult = true
        #expect(adapter.magic.allows(effect, on: Self.foe, by: .player))
        host.fakeMagic.npcSources.boundWeaponResult = FormID(0x800)
        #expect(adapter.magic.boundWeapon(of: effect) == FormID(0x800))
    }

    // MARK: - Spells in the hands

    @Test func aChangeOfHandsPutsSpellsInAndOut() throws {
        let book = FakeSpellbookRuntimePort()
        let (old, new) = (ReferenceKey.generated(8), ReferenceKey.generated(9))
        book.stateResult = SpellbookState(leftHand: old)
        book.equipResult = SpellEquipChange(
            hands: .rightHand, unequippedSpells: [], unequippedItems: []
        )
        let hands = CombatSpellHands(book: book, holder: .player)
        hands.unready(keeping: [.left: old])
        #expect(book.unequipCalls.isEmpty)
        hands.unready(keeping: [.left: new])
        #expect(book.unequipCalls.map(\.hand) == [.left])
        try hands.ready([.left: old, .right: new], inventory: .player)
        #expect(book.equipCalls.map(\.spell) == [new])
    }

    @Test func aRestrainedActorAndABlowWithoutAHit() {
        let effects = EffectsWorldAdapter(game: host, now: { .distantPast })
        #expect(!effects.isRestrained(Self.foe))
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.scriptedStateResult = ScriptedReferenceState(
            flags: [ScriptedStateName.restrained: true]
        )
        host.fakeScripts.bridge = bridge
        #expect(effects.isRestrained(Self.foe))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: .zero
        )
        host.fakeCombat.combatHostilityResult = .neutral
        bridge.actorFlagsResult = []
        effects.noteAttack(on: Self.foe, by: .player)
        #expect(host.fakeCrime.reportAssaultCalls.map(\.aggressor) == [.player])
        #expect(host.fakeMagic.archetypeActions.endCalmCalls == [Self.foe])
    }

    /// An arrow in the land is drawn where it hit; one in an actor that is not drawn is not.
    @Test func hungArrowsAreDrawnWhereTheyHit() {
        let effects = EffectsWorldAdapter(game: host, now: { .distantPast })
        #expect(effects.effectPlacement.hungModels().isEmpty)
        let archery = FakeArcheryRuntimePort()
        host.fakeCombat.archery = archery
        let world = MatrixMath.placement(position: .one, rotation: .zero, scale: 1)
        archery.projectiles.hung = [
            HungProjectile(id: 1, place: .world(world, in: .interior(FormID(1))), model: "a.nif"),
            HungProjectile(
                id: 2, place: .node("Spine", of: Self.foe, local: world), model: "b.nif"
            )
        ]
        #expect(effects.effectPlacement.hungModels().map(\.path) == ["a.nif"])
    }
}
