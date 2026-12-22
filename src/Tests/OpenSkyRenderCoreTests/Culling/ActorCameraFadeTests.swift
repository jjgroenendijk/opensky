// The actor the camera's sweep touches near the eye fades out, its drawn alpha following
// at 1 per second; the player fades when the eye is inside its capsule, never below 0.1.

@testable import OpenSkyRenderCore
import simd
import Testing

struct ActorCameraFadeTests {
    private static let frame: Float = 1.0 / 60
    private static let pivot = SIMD3<Float>(0, 0, 120)

    /// An upright capsule of radius 18 and height 128 standing at `x`, `y`.
    private static func actor(_ formID: UInt32, x: Float, y: Float = 0)
        -> ActorCameraFade.Candidate
    {
        ActorCameraFade.Candidate(formID: formID, bodies: [
            ActorCameraFade.Body(
                start: SIMD3(x, y, 18), end: SIMD3(x, y, 110), radius: 18, boundRadius: 64
            )
        ])
    }

    private static let player = ActorCameraFade.Target(
        formID: 0x14, feet: .zero, radius: 18, height: 128, seatedHead: nil
    )

    private static func scene(
        eye: SIMD3<Float>, actors: [ActorCameraFade.Candidate],
        camera: ActorCameraFade.Camera = .startsFades, target: ActorCameraFade.Target? = player
    ) -> ActorCameraFade.Scene {
        ActorCameraFade.Scene(
            camera: camera,
            eye: eye,
            pivot: pivot,
            actors: actors,
            target: target
        )
    }

    nonisolated private static func shown(_: UInt32) -> ActorCameraFade.Drawing {
        .inView
    }

    private static func run(
        _ fade: inout ActorCameraFade, _ scene: ActorCameraFade.Scene?, seconds: Float,
        looks: [UInt32: ActorCameraFade.Look] = [:],
        drawing: (UInt32) -> ActorCameraFade.Drawing = Self.shown
    ) {
        for _ in 0 ..< Int((seconds / frame).rounded()) {
            fade.advance(
                scene: scene, looks: looks, seconds: frame, drawing: drawing
            )
        }
    }

    @Test func aNeighbourBesideTheSweepStaysSolid() {
        // Riders on one bench: the orbit behind the player passes 40 units from each.
        let riders = [Self.actor(2, x: 60), Self.actor(3, x: -65)]
        let eye = SIMD3<Float>(0, -180, 130)
        #expect(ActorCameraFade
            .choose(in: Self.scene(eye: eye, actors: riders, target: nil)) == nil)
    }

    @Test func anEyeNearABodyPicksThatBody() {
        let npc = Self.actor(5, x: 0, y: -80)
        let eye = SIMD3<Float>(0, -70, 100)
        #expect(ActorCameraFade
            .choose(in: Self.scene(eye: eye, actors: [npc], target: nil)) == 5)
        // The sweep passes the NPC far from the eye: it stays solid.
        let far = SIMD3<Float>(0, -400, 100)
        #expect(ActorCameraFade
            .choose(in: Self.scene(eye: far, actors: [npc], target: nil)) == nil)
    }

    @Test func theLastActorAlongTheSweepWins() {
        let eye = SIMD3<Float>(0, -140, 100)
        let actors = [Self.actor(7, x: 0, y: -130), Self.actor(6, x: 0, y: -50)]
        #expect(ActorCameraFade
            .choose(in: Self.scene(eye: eye, actors: actors, target: nil)) == 7)
    }

    /// A blocker hides the actors behind it, and its contact point stands in for the eye:
    /// an actor in front fades when it is near the blocker, however far the eye wants to be.
    @Test func aBlockerEndsTheSweepAtItsContactPoint() {
        let npc = Self.actor(5, x: 0, y: -80)
        var scene = Self.scene(eye: SIMD3(0, -110, 110), actors: [npc], target: nil)
        scene.wantedEye = SIMD3(0, -400, 100)
        #expect(ActorCameraFade.choose(in: scene) == nil)
        scene.blocker = ActorCameraFade.Blocker(along: 0.3, contact: SIMD3(0, -135, 113))
        #expect(ActorCameraFade.choose(in: scene) == 5)
        scene.blocker = ActorCameraFade.Blocker(along: 0.05, contact: SIMD3(0, -35, 119))
        #expect(ActorCameraFade.choose(in: scene) == nil)
    }

    @Test func aSweepFromInsideABodyTouchesItAtTheStart() {
        let body = ActorCameraFade.Body(start: SIMD3(0, 0, 0), end: SIMD3(0, 0, 100), radius: 10)
        let hit = ActorCameraFade.sweep(
            from: SIMD3(0, 0, 50),
            to: SIMD3(0, -200, 50),
            against: body
        )
        #expect(hit?.along == 0)
        let side = ActorCameraFade.sweep(
            from: SIMD3(-100, 0, 50),
            to: SIMD3(100, 0, 50),
            against: body
        )
        // The sphere of 15 touches the capsule of 10 at x = -25.
        #expect(side.map { abs($0.along - 0.375) < 1e-3 } == true)
        #expect(side.map { abs($0.contact.x + 10) < 1e-2 } == true)
    }

    @Test func anActorFadesOutAndBackInAtTheDrawnRate() {
        var fade = ActorCameraFade()
        let near = [Self.actor(7, x: 0, y: -80)]
        let inside = Self.scene(eye: SIMD3(0, -70, 100), actors: near)
        Self.run(&fade, inside, seconds: 0.5)
        // The amount is 0 after 0.5 s; the drawn alpha has moved 0.5.
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.5) < 0.02)
        Self.run(&fade, inside, seconds: 0.6)
        #expect(fade.fadeOuts[7] == 1)
        let away = Self.scene(eye: SIMD3(0, 200, 150), actors: near)
        Self.run(&fade, away, seconds: 0.5)
        #expect(fade.chosen == nil)
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.5) < 0.02)
        Self.run(&fade, away, seconds: 0.6)
        #expect(fade.fadeOuts[7] == nil)
    }

    @Test func theDrawnAlphaMovesAtMostATenthInAFrame() {
        var fade = ActorCameraFade()
        let inside = Self.scene(eye: SIMD3(0, -70, 100), actors: [Self.actor(7, x: 0, y: -80)])
        fade.advance(
            scene: inside, looks: [:], seconds: 1, drawing: Self.shown
        )
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.1) < 1e-5)
    }

    @Test func thePlayerFadesToATenthWhenTheEyeIsInsideIt() {
        var fade = ActorCameraFade()
        let inside = Self.scene(eye: SIMD3(30, 0, 100), actors: [])
        Self.run(&fade, inside, seconds: 2)
        #expect(fade.chosen == 0x14)
        #expect(abs((fade.fadeOuts[0x14] ?? 0) - 0.9) < 1e-4)
        #expect(ActorCameraFade.choose(in: Self.scene(
            eye: SIMD3(60, 0, 100),
            actors: [],
            target: Self.player
        )) == nil)
    }

    private static func look(
        invisibility: Float = 0, script: Float? = nil, fades: Bool = false, minimum: Float = 0
    ) -> ActorCameraFade.Look {
        var look = ActorCameraFade.Look()
        look.invisibility = invisibility
        look.scriptAlpha = script
        look.scriptFades = fades
        look.minimumAlpha = minimum
        return look
    }

    /// Invisibility and a script's alpha multiply, with no camera near the actor.
    @Test func invisibilityAndScriptAlphaMultiply() {
        var fade = ActorCameraFade()
        let looks: [UInt32: ActorCameraFade.Look] = [
            7: Self.look(invisibility: 50, script: 0.5, fades: true),
            8: Self.look(invisibility: 250),
            0x14: Self.look(invisibility: 100, minimum: ActorCameraFade.playerMinimumAlpha)
        ]
        Self.run(&fade, nil, seconds: 0.5, looks: looks)
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.5) < 0.02)
        Self.run(&fade, nil, seconds: 1, looks: looks)
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.75) < 1e-4)
        #expect(fade.fadeOuts[8] == 1)
        #expect(abs((fade.fadeOuts[0x14] ?? 0) - 0.9) < 1e-4)
        Self.run(&fade, nil, seconds: 1.1)
        #expect(fade.fadeOuts.isEmpty)
    }

    /// A script call without a fade puts the drawn alpha on its target at once.
    @Test func aScriptAlphaWithoutAFadeJumps() {
        var fade = ActorCameraFade()
        fade.advance(
            scene: nil, looks: [7: Self.look(script: 0.25)], seconds: Self.frame,
            drawing: Self.shown
        )
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.75) < 1e-5)
        fade.advance(
            scene: nil, looks: [7: Self.look(script: 1)], seconds: Self.frame, drawing: Self.shown
        )
        #expect(fade.fadeOuts.isEmpty)
    }

    /// A new model starts whole: it jumps to an alpha set without a fade, and moves to one
    /// set with a fade.
    @Test func aNewModelFollowsTheScriptAlphaAgain() {
        for fades in [false, true] {
            var fade = ActorCameraFade()
            let looks = [UInt32(7): Self.look(script: 0, fades: fades)]
            Self.run(&fade, nil, seconds: 1.1, looks: looks)
            #expect(fade.fadeOuts[7] == 1)
            Self.run(&fade, nil, seconds: Self.frame, looks: looks) { _ in .noModel }
            #expect(fade.fadeOuts.isEmpty)
            Self.run(&fade, nil, seconds: Self.frame, looks: looks)
            #expect(abs((fade.fadeOuts[7] ?? 0) - (fades ? Self.frame : 1)) < 1e-5)
        }
    }

    /// Only a frame that draws the actor moves its drawn alpha.
    @Test func anActorOutOfViewKeepsItsDrawnAlpha() {
        var fade = ActorCameraFade()
        let looks = [UInt32(7): Self.look(script: 0, fades: true)]
        Self.run(&fade, nil, seconds: 0.5, looks: looks)
        let before = fade.fadeOuts[7]
        Self.run(&fade, nil, seconds: 1, looks: looks) { _ in .outOfView }
        #expect(before != nil)
        #expect(fade.fadeOuts[7] == before)
        // An alpha set without a fade while out of view holds in the next drawn frame.
        let jump = [UInt32(7): Self.look(script: 0.25)]
        Self.run(&fade, nil, seconds: 1, looks: jump) { _ in .outOfView }
        #expect(fade.fadeOuts[7] == before)
        Self.run(&fade, nil, seconds: Self.frame, looks: jump)
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.75) < 1e-5)
    }

    /// The camera's fade amount multiplies with the script's alpha.
    @Test func aCameraFadeKeepsTheScriptAlpha() {
        var fade = ActorCameraFade()
        let near = [Self.actor(7, x: 0, y: -80)]
        let looks = [UInt32(7): Self.look(script: 0.5)]
        let inside = Self.scene(eye: SIMD3(0, -70, 100), actors: near)
        Self.run(&fade, inside, seconds: 1.1, looks: looks)
        #expect(fade.fadeOuts[7] == 1)
        Self.run(
            &fade,
            Self.scene(eye: SIMD3(0, 200, 150), actors: near),
            seconds: 1.5,
            looks: looks
        )
        #expect(abs((fade.fadeOuts[7] ?? 0) - 0.5) < 1e-4)
    }

    @Test func aTallerPlayerFadesSoonerFromAbove() {
        let tall = ActorCameraFade.Target(
            formID: 0x14, feet: .zero, radius: 18, height: 184, seatedHead: nil
        )
        // 30 units out from the axis and 30 above the head, lowered by 184 - 124 = 60.
        let eye = SIMD3<Float>(0, 30, 214)
        #expect(ActorCameraFade.isInside(eye: eye, target: tall))
        #expect(!ActorCameraFade.isInside(eye: eye, target: Self.player))
    }

    @Test func aSeatedPlayerFadesNearItsHead() {
        let seated = ActorCameraFade.Target(
            formID: 0x14, feet: .zero, radius: 18, height: 128, seatedHead: SIMD3(0, 0, 90)
        )
        #expect(ActorCameraFade.isInside(eye: SIMD3(0, -40, 90), target: seated))
        #expect(!ActorCameraFade.isInside(eye: SIMD3(0, -50, 90), target: seated))
    }

    @Test func firstPersonStartsNoFadeAndLetsTheHeldActorGo() {
        var fade = ActorCameraFade()
        let near = [Self.actor(7, x: 0, y: -80)]
        Self.run(&fade, Self.scene(eye: SIMD3(0, -70, 100), actors: near), seconds: 1.1)
        #expect(fade.fadeOuts[7] == 1)
        let firstPerson = Self.scene(eye: SIMD3(0, -70, 100), actors: near, camera: .holdsFades)
        fade.advance(
            scene: firstPerson, looks: [:], seconds: Self.frame, drawing: Self.shown
        )
        #expect(fade.chosen == nil)
        Self.run(&fade, firstPerson, seconds: 1.1)
        #expect(fade.fadeOuts[7] == nil)
    }

    @Test func aFrozenCameraChoosesNothing() {
        var fade = ActorCameraFade()
        let near = [Self.actor(7, x: 0, y: -80)]
        let frozen = Self.scene(eye: SIMD3(0, -70, 100), actors: near, camera: .frozen)
        Self.run(&fade, frozen, seconds: 0.5)
        #expect(fade.chosen == nil)
        #expect(fade.fadeOuts.isEmpty)
    }

    @Test func anActorStillFadingInWaitsBeforeItFadesAgain() {
        var fade = ActorCameraFade()
        let near = [Self.actor(7, x: 0, y: -80)]
        let inside = Self.scene(eye: SIMD3(0, -70, 100), actors: near)
        Self.run(&fade, inside, seconds: 1.1)
        Self.run(&fade, Self.scene(eye: SIMD3(0, 200, 150), actors: near), seconds: 0.25)
        // Back inside while its amount is still rising: not held this frame.
        fade.advance(
            scene: inside, looks: [:], seconds: Self.frame, drawing: Self.shown
        )
        #expect(fade.chosen == nil)
        Self.run(&fade, inside, seconds: 0.4)
        #expect(fade.chosen == 7)
    }
}
