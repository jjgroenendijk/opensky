// The third-person eye's offset: the draw and sheathe events that change it, its glide, and
// the mount's own offsets (docs/skyrim/camera/player-camera.md#the-third-person-pivot).

@testable import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldInterface
import simd
import Testing

struct ThirdPersonFramingTests {
    @Test func aNewGameStaysAtZeroUntilTheFirstChange() {
        var framing = ThirdPersonFraming()
        framing.hear("FootLeft")
        framing.hear("BeginWeaponSheathe")
        framing.advance(mount: nil, dt: 1)
        #expect(framing.offset == .zero && framing.target == .zero)
        framing.hear("weaponSheathe")
        #expect(framing.target == SIMD3(30, 0, -10))
    }

    @Test(arguments: ["BeginWeaponDraw", "weaponDraw", "WEAPONDRAW"])
    func aDrawGlidesByThreeTimesTheFrameTime(event: String) {
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponAway)
        #expect(framing.offset == SIMD3(30, 0, -10))
        framing.hear(event)
        framing.advance(mount: nil, dt: 0.1)
        #expect(simd_distance(framing.offset, SIMD3(21, -30, -1)) < 1e-3)
        framing.advance(mount: nil, dt: 0)
        #expect(simd_distance(framing.offset, SIMD3(21, -30, -1)) < 1e-3)
        framing.advance(mount: nil, dt: 0.4)
        #expect(framing.offset == SIMD3(0, -100, 20))
    }

    @Test func enteringThirdPersonStartsAtTheTarget() {
        var framing = ThirdPersonFraming()
        framing.hear("weaponDraw")
        framing.snap()
        #expect(framing.offset == ThirdPersonFraming.weaponDrawn)
    }

    /// The same events move the mount's camera. The offset on foot changes with it.
    @Test func aRiderHasTheMountsOffsets() {
        let horse = SIMD3<Float>(0, -300, 0)
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponAway)
        framing.advance(mount: horse, dt: 0.01)
        #expect(framing.riderOffset == horse)
        framing.hear("BeginWeaponDraw")
        framing.advance(mount: horse, dt: 1)
        #expect(framing.riderOffset == SIMD3(0, -150, 90))
        #expect(framing.offset == ThirdPersonFraming.weaponDrawn)
        framing.advance(mount: nil, dt: 0.01)
        #expect(framing.riderOffset == nil)
    }

    /// A sword, a bow, or a crossbow that gives way to fists, a staff, a spell, or a torch.
    @Test(arguments: zip([1, 7, 12, 1], [0, 8, 9, 11] as [Int32]))
    func aRidersLostWeaponIsPutAwayAtOnce(old: Int32, new: Int32) {
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponDrawn)
        framing.note(rightHandType: old, isRiding: true)
        #expect(framing.target == ThirdPersonFraming.weaponDrawn)
        var walker = framing
        walker.note(rightHandType: new, isRiding: false)
        #expect(walker.target == ThirdPersonFraming.weaponDrawn, "on foot only the event counts")
        framing.note(rightHandType: new, isRiding: true)
        #expect(framing.target == ThirdPersonFraming.weaponAway)
        #expect(framing.offset == ThirdPersonFraming.weaponDrawn, "the eye glides there")
    }

    @Test func aRidersNewWeaponChangesNothing() {
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponDrawn)
        for type: Int32 in [0, 1, 5] {
            framing.note(rightHandType: type, isRiding: true)
        }
        #expect(framing.target == ThirdPersonFraming.weaponDrawn)
    }

    @Test func bothEndsOfABeastFormPutTheWeaponAway() {
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponDrawn)
        framing.note(isBeast: false)
        #expect(framing.target == ThirdPersonFraming.weaponDrawn)
        framing.note(isBeast: true)
        #expect(framing.target == ThirdPersonFraming.weaponAway)
        framing.hear("weaponDraw")
        framing.note(isBeast: true)
        #expect(framing.target == ThirdPersonFraming.weaponDrawn)
        framing.note(isBeast: false)
        #expect(framing.target == ThirdPersonFraming.weaponAway)
    }

    /// Looking east, right is -Y. The drawn weapon puts the eye 100 units further back.
    @Test func theEyeSitsAtTheOffsetBesideThePivot() {
        let offset = ThirdPersonCamera.idealOffset(
            yaw: 0, pitch: 0, framing: ThirdPersonFraming.weaponDrawn, distance: 155
        )
        #expect(simd_distance(offset, SIMD3(-255, 0, 20)) < 1e-3)
        var camera = ThirdPersonCamera()
        let eye = camera.resolve(
            pivot: .zero, yaw: 0, pitch: 0, framing: ThirdPersonFraming.weaponDrawn,
            distance: 155, collisionQuery: { _ in [] }
        )
        #expect(simd_distance(eye, SIMD3(-255, 0, 20)) < 1e-3)
        // The pick ray leaves the forward part out.
        let ray = PlayerViewRay.make(
            mode: .thirdPerson, camera: FreeFlyCamera(position: .zero, yaw: 0, pitch: 0),
            pivot: .zero, framing: ThirdPersonFraming.weaponDrawn
        )
        #expect(ray.map { simd_distance($0.origin, SIMD3(0, 0, 20)) < 1e-3 } == true)
    }

    @Test func aRideStartsAtTheMountsOffsetWithADrawnWeaponToo() {
        let horse = SIMD3<Float>(0, -300, 0)
        var framing = ThirdPersonFraming(target: ThirdPersonFraming.weaponDrawn)
        framing.beginRide(offset: horse)
        #expect(framing.riderOffset == horse)
        framing.advance(mount: horse, dt: 0.1)
        #expect(framing.riderOffset != horse, "then it glides to the drawn weapon's offset")
    }
}
