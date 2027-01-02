// CameraInputState press/release -> axis logic + look-delta draining (todo
// 2.8). AppKit-free, so fully unit-testable.

import OpenSkyRenderCore
@testable import OpenSkyRendering
import Testing

/// `CameraInputState` is main-actor state by design — the view writes it and
/// the renderer drains it, both on the main thread — so the suite runs there.
@MainActor
struct CameraInputStateTests {
    @Test
    func heldKeysMapToAxes() {
        let state = CameraInputState()
        state.press(.forward)
        state.press(.right)
        state.press(.up)
        let input = state.makeInput(dt: 1)
        #expect(input.moveForward == 1)
        #expect(input.moveRight == 1)
        #expect(input.moveUp == 1)
    }

    @Test
    func opposingKeysCancel() {
        let state = CameraInputState()
        state.press(.forward)
        state.press(.back)
        let input = state.makeInput(dt: 1)
        #expect(input.moveForward == 0)
    }

    @Test
    func releaseClearsAxis() {
        let state = CameraInputState()
        state.press(.left)
        state.release(.left)
        #expect(state.makeInput(dt: 1).moveRight == 0)
    }

    @Test
    func boostFlows() {
        let state = CameraInputState()
        state.setBoost(true)
        #expect(state.makeInput(dt: 1).boost)
        state.setBoost(false)
        #expect(!state.makeInput(dt: 1).boost)
    }

    @Test
    func lookDeltasAccumulateThenDrain() {
        let state = CameraInputState()
        state.addLook(right: 3, up: -2)
        state.addLook(right: 1, up: 5)
        let first = state.makeInput(dt: 1)
        #expect(first.lookRight == 4)
        #expect(first.lookUp == 3)
        // Drained: next frame with no motion is zero.
        let second = state.makeInput(dt: 1)
        #expect(second.lookRight == 0)
        #expect(second.lookUp == 0)
    }

    @Test
    func releaseAllClearsEverything() {
        let state = CameraInputState()
        state.press(.forward)
        state.setBoost(true)
        state.addLook(right: 10, up: 10)
        state.releaseAll()
        let input = state.makeInput(dt: 1)
        #expect(input.moveForward == 0)
        #expect(!input.boost)
        #expect(input.lookRight == 0)
        #expect(input.lookUp == 0)
    }

    @Test
    func dtPassesThrough() {
        #expect(CameraInputState().makeInput(dt: 0.016).dt == 0.016)
    }

    @Test
    func activationLatchesUntilConsumed() {
        let state = CameraInputState()
        state.requestActivation()
        _ = state.makeInput(dt: 0.016)
        #expect(state.consumeActivation())
        #expect(!state.consumeActivation())
    }

    @Test
    func cameraModeCycleDrainsWithInputFrame() {
        let state = CameraInputState()
        state.pressPointOfView()
        #expect(state.makeInput(dt: 0.016).pointOfViewPressed)
        #expect(!state.makeInput(dt: 0.016).pointOfViewPressed)
    }

    @Test
    func theJumpLevelStaysUntilReleaseAndShowsWhilePaused() {
        let state = CameraInputState()
        state.setJumpHeld(true)
        #expect(state.makeInput(dt: 0.016).jumpHeld)
        #expect(state.makeInput(dt: 0).jumpHeld)
        state.releaseAll()
        #expect(!state.makeInput(dt: 0.016).jumpHeld)
    }

    @Test
    func jumpLatchesUntilOneFrameDrainsIt() {
        let state = CameraInputState()
        state.requestJump()
        #expect(state.makeInput(dt: 0.016).jump)
        #expect(!state.makeInput(dt: 0.016).jump)
    }

    @Test
    func sprintFollowsTheHeldKey() {
        let state = CameraInputState()
        state.setSprint(true)
        #expect(state.makeInput(dt: 0.016).sprint)
        state.setSprint(false)
        #expect(!state.makeInput(dt: 0.016).sprint)
    }

    @Test
    func sneakIsAToggleThatSurvivesCaptureLoss() {
        let state = CameraInputState()
        state.toggleSneak()
        #expect(state.makeInput(dt: 0.016).sneak)
        // Sneak is a mode, not a held key: releasing capture must not stand the
        // player up, while sprint and a pending jump are dropped.
        state.setSprint(true)
        state.requestJump()
        state.releaseAll()
        let input = state.makeInput(dt: 0.016)
        #expect(input.sneak)
        #expect(!input.sprint)
        #expect(!input.jump)

        state.toggleSneak()
        #expect(!state.makeInput(dt: 0.016).sneak)
    }

    @Test
    func aTapOfSprintReachesOneFrameAndASprintIgnoresTheSneakKey() {
        let state = CameraInputState()
        state.setSprint(true)
        state.setSprint(false)
        #expect(state.makeInput(dt: 0.016).sprint)
        #expect(!state.makeInput(dt: 0.016).sprint)
        state.isSneakKeyIdle = true
        state.toggleSneak()
        state.isSneakKeyIdle = false
        #expect(!state.makeInput(dt: 0.016).sneak)
    }

    @Test
    func aFrameWithNoTimeKeepsOneShotPressesForTheNextStep() {
        let state = CameraInputState()
        state.requestJump()
        state.addLook(right: 4, up: 0)
        state.press(.forward)
        let paused = state.makeInput(dt: 0)
        #expect(!paused.jump)
        #expect(paused.lookRight == 0)
        let stepped = state.makeInput(dt: 1.0 / 60)
        #expect(stepped.jump)
        #expect(stepped.lookRight == 4)
        #expect(stepped.moveForward == 1)
    }

    @Test
    func theStickAddsToTheKeysAndForwardEndsAutoMove() {
        let state = CameraInputState()
        state.press(.right)
        state.setAnalogMove(SIMD2(0.5, 0))
        #expect(state.makeInput(dt: 1).moveRight == 1, "keys and stick together stay within 1")
        state.toggleAutoMove()
        state.setAnalogMove(SIMD2(-0.25, 0))
        #expect(state.makeInput(dt: 1).moveForward == 1, "a sideways push keeps Auto-Move")
        #expect(state.makeInput(dt: 1).moveRight == 0.75)
        state.setAnalogMove(SIMD2(0, 0.5))
        #expect(state.makeInput(dt: 1).moveForward == 0.5, "a forward push ends Auto-Move")
    }

    /// Toggle POV sends a press and, once, a release; the wheel steps add up until the
    /// next frame drains them. A held body keeps both, because they move the camera.
    @Test
    func togglePOVAndTheWheelReachOneFrame() {
        let state = CameraInputState()
        state.releasePointOfView()
        #expect(!state.makeInput(dt: 1).pointOfViewReleased, "no release without a press")
        state.pressPointOfView()
        state.addZoom(steps: 1)
        state.addZoom(steps: 2)
        state.releasePointOfView()
        state.releasePointOfView()
        let input = state.makeInput(dt: 1)
        #expect(input.pointOfViewPressed)
        #expect(input.pointOfViewReleased)
        #expect(input.zoomSteps == 3)
        let still = input.holdingStill
        #expect(still.pointOfViewReleased)
        #expect(still.zoomSteps == 3)
        let next = state.makeInput(dt: 1)
        #expect(!next.pointOfViewReleased)
        #expect(next.zoomSteps == 0)
    }

    /// A driven player neither walks nor jumps, but it still looks round.
    @Test func aStandingInputKeepsTheLook() {
        let input = CameraInput(
            moveForward: 1, moveRight: 1, moveUp: 1, lookRight: 0.5, sprint: true, jump: true, dt: 1
        ).standingStill
        #expect(input.moveForward == 0 && input.moveRight == 0 && input.moveUp == 0)
        #expect(!input.sprint && !input.jump)
        #expect(input.lookRight == 0.5)
    }
}
