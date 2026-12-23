// The coordinator turns clip annotations into calls on its world port: sounds at
// the source, camera shake from the source, and head tracking holds.

@testable import OpenSkyActorPresentation
@testable import OpenSkyBehavior
@testable import OpenSkyFormatsESM
import simd
import Testing

private struct PlayedSound {
    let editorID: String
    let position: SIMD3<Float>?
    var node: String?
}

@MainActor
private final class FakeAnimationEventWorld: AnimationEventWorld {
    var positions: [ReferenceKey: SIMD3<Float>] = [:]
    var nodes: [String: SIMD3<Float>] = [:]
    var released: [(String, ReferenceKey)] = []
    var knownSounds: Set<String> = []
    var played: [PlayedSound] = []
    var stopped: [(String, ReferenceKey)] = []
    var shakes: [(SIMD3<Float>, Float)] = []
    var headTracking: [(Bool, ReferenceKey)] = []
    var scriptEvents: [(String, ReferenceKey)] = []
    var effectGraphEvents: [(String, ReferenceKey)] = []
    var furnitureGraphEvents: [(String, ReferenceKey)] = []
    var soundTypes: [(UInt32, ReferenceKey)] = []
    var endedSources: [ReferenceKey] = []
    var weaponSounds: [(WeaponSoundEvent, ReferenceKey)] = []
    var renamed: [String: String?] = [:]

    func engineEvent(_ name: String, from _: ReferenceKey) -> String? {
        guard let change = renamed[name] else { return name }
        return change
    }

    func animationEventPosition(of source: ReferenceKey) -> SIMD3<Float>? {
        positions[source]
    }

    func playAnimationSound(
        editorID: String, source: ReferenceKey, node: String?, at position: SIMD3<Float>?
    ) -> Bool {
        played.append(PlayedSound(editorID: editorID, position: position, node: node))
        return knownSounds.contains(editorID)
    }

    func animationEventPosition(of _: ReferenceKey, node: String) -> SIMD3<Float>? {
        nodes[node]
    }

    func stopAnimationSound(editorID: String, source: ReferenceKey) {
        stopped.append((editorID, source))
    }

    func releaseAnimationSound(editorID: String, source: ReferenceKey) {
        released.append((editorID, source))
    }

    func shakeCamera(from position: SIMD3<Float>, strength: Float) {
        shakes.append((position, strength))
    }

    func setHeadTracking(_ enabled: Bool, for actor: ReferenceKey) {
        headTracking.append((enabled, actor))
    }

    func sendScriptAnimationEvent(_ name: String, from source: ReferenceKey) {
        scriptEvents.append((name, source))
    }

    func sendEffectGraphEvent(_ name: String, from source: ReferenceKey) {
        effectGraphEvents.append((name, source))
    }

    func sendFurnitureGraphEvent(_ name: String, from source: ReferenceKey) {
        furnitureGraphEvents.append((name, source))
    }

    func playSoundType(_ type: UInt32, source: ReferenceKey, at _: SIMD3<Float>) -> Bool {
        soundTypes.append((type, source))
        return true
    }

    func endAnimationSounds(source: ReferenceKey) {
        endedSources.append(source)
    }

    func playWeaponSound(
        _ event: WeaponSoundEvent, source: ReferenceKey, at _: SIMD3<Float>
    ) -> Bool {
        weaponSounds.append((event, source))
        return true
    }
}

@MainActor
struct AnimationEventCoordinatorTests {
    private let actor = ReferenceKey.plugin(name: "test.esp", objectID: 0x10)

    private func make() -> (AnimationEventCoordinator, FakeAnimationEventWorld) {
        let world = FakeAnimationEventWorld()
        world.positions = [actor: SIMD3(1, 2, 3), .player: SIMD3(0, 0, 0)]
        world.knownSounds = ["TestClap"]
        let coordinator = AnimationEventCoordinator(world: world)
        return (coordinator, world)
    }

    /// The furniture the source sits in hears the same events as its effect graphs.
    @Test func everyEventReachesTheSourcesEffectAndFurnitureGraphsUnlessOneRaisedIt() {
        let (coordinator, world) = make()
        coordinator.handle("MLh_SpellFire_Event", from: actor)
        coordinator.handle("SoundPlay.TestClap", from: actor, reachesEffectGraphs: false)
        #expect(world.effectGraphEvents.map(\.0) == ["MLh_SpellFire_Event"])
        #expect(world.effectGraphEvents.first?.1 == actor)
        #expect(world.furnitureGraphEvents.map(\.0) == ["MLh_SpellFire_Event"])
    }

    /// A mod's response files can give the head tracking action to another event.
    @Test func aRenamedEventRunsTheActionItAsksFor() {
        let (coordinator, world) = make()
        world.renamed = ["MyLook": "HeadTrackingOff", "HeadTrackingOff": nil]
        #expect(coordinator.handle("HeadTrackingOff", from: actor) == nil)
        #expect(coordinator.handle("MyLook", from: actor) == .headTracking(enabled: false))
        #expect(world.headTracking.map(\.0) == [false])
        #expect(world.effectGraphEvents.map(\.0) == ["HeadTrackingOff", "MyLook"])
    }

    /// A missing node still plays, with no position; no node part plays nothing.
    @Test func soundPlayAtFollowsTheNamedNodeElsePlaysUnplaced() {
        let (coordinator, world) = make()
        world.nodes = ["NPC Head [Head]": SIMD3(1, 2, 120)]
        coordinator.handle("SoundPlayAt.TestClap.NPC Head [Head]", from: actor)
        coordinator.handle("SoundPlayAt.TestClap.NoSuchNode", from: actor)
        coordinator.handle("SoundPlayAt.TestClap", from: actor)
        #expect(world.played.map(\.position) == [SIMD3(1, 2, 120), nil])
        #expect(world.played.map(\.node) == ["NPC Head [Head]", nil])
    }

    @Test func releaseLetsTheLoopFinish() {
        let (coordinator, world) = make()
        coordinator.handle("SoundRelease.TestLoop", from: actor)
        #expect(world.released.map(\.0) == ["TestLoop"])
        #expect(world.stopped.isEmpty)
    }

    @Test func aSoundPlaysWhereTheSourceStands() {
        let (coordinator, world) = make()
        coordinator.handle("SoundPlay.TestClap", from: actor)
        #expect(world.played.count == 1)
        #expect(world.played.first?.editorID == "TestClap")
        #expect(world.played.first?.position == SIMD3(1, 2, 3))
        #expect(coordinator.missingSounds.isEmpty)
        #expect(coordinator.readout == ["sound play: 1"])
    }

    @Test func aSoundNoRecordHasIsListed() {
        let (coordinator, world) = make()
        coordinator.handle("SoundPlay.TestMissing", from: actor)
        #expect(coordinator.missingSounds == ["TestMissing"])
        #expect(world.played.count == 1)
    }

    @Test func anUnloadedSourceIsSilent() {
        let (coordinator, world) = make()
        let gone = ReferenceKey.plugin(name: "test.esp", objectID: 0x99)
        #expect(coordinator.handle("SoundPlay.TestClap", from: gone) == nil)
        #expect(world.played.isEmpty)
    }

    @Test func stopShakeAndHeadTrackingReachTheWorld() {
        let (coordinator, world) = make()
        coordinator.handle("SoundStop.TestLoop", from: actor)
        coordinator.handle("CameraShake.0.5", from: actor)
        coordinator.handle("HeadTrackingOff", from: actor)
        #expect(world.stopped.first?.0 == "TestLoop")
        #expect(world.shakes.first?.0 == SIMD3(1, 2, 3))
        #expect(world.shakes.first?.1 == 0.5)
        #expect(world.headTracking.first?.0 == false)
        #expect(coordinator.lastEvent?.hasPrefix("HeadTrackingOff") == true)
    }

    @Test func aFunctionEventReachesTheSourcesScripts() {
        let (coordinator, world) = make()
        coordinator.handle("Func.TestBiteEffect", from: actor)
        #expect(world.scriptEvents.map(\.0) == ["TestBiteEffect"])
        #expect(world.scriptEvents.first?.1 == actor)
        #expect(coordinator.readout == ["script event: 1"])
    }

    @Test func offOrAGraphEventDoesNothing() {
        let (coordinator, world) = make()
        #expect(coordinator.handle("FootLeft", from: actor) == nil)
        coordinator.isEnabled = false
        #expect(coordinator.handle("SoundPlay.TestClap", from: actor) == nil)
        #expect(world.played.isEmpty)
        #expect(coordinator.counts.isEmpty)
    }

    @Test func headTrackingOffHoldsTheActorUntilOn() {
        let tracking = HeadTrackingCoordinator()
        tracking.setHeadTracking(false, for: actor)
        #expect(tracking.heldForward == [actor])
        tracking.setHeadTracking(true, for: actor)
        #expect(tracking.heldForward.isEmpty)
    }

    @Test func aSoundTypeEventPlaysTheActorsSoundType() {
        let (coordinator, world) = make()
        coordinator.handle("enum_Awake", from: actor)
        coordinator.handle("enum_idle", from: actor)
        #expect(world.soundTypes.map(\.0) == [7, 0])
        #expect(coordinator.readout == ["sound type: 2"])
    }

    @Test func soundAnimationEndEndsTheSourcesLoops() {
        let (coordinator, world) = make()
        coordinator.handle("SoundAnimationEnd", from: actor)
        #expect(world.endedSources == [actor])
    }

    /// The draw, sheathe, and swing events sound the held weapon, without case.
    @Test func weaponEventsSoundTheHeldWeapon() {
        let (coordinator, world) = make()
        for name in [
            "BeginWeaponDraw",
            "weaponSwing",
            "weaponLeftSwing",
            "attackStop",
            "beginweaponsheathe",
            "SoundPlay.TestClap"
        ] {
            coordinator.handle(name, from: actor)
        }
        #expect(world.weaponSounds.map(\.0) == [
            .draw, .swing(leftHand: false), .swing(leftHand: true), .attackEnd, .sheathe
        ])
        #expect(WeaponSoundEvent("weaponLeftSwing")?.isLeftHand == true)
        #expect(WeaponSoundEvent("HitFrame") == nil)
    }
}
