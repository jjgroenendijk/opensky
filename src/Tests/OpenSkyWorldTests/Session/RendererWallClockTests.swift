// The live frame clocks read the renderer's `WallClock`, so a manual clock
// steps game time and world time by an exact amount.

import Foundation
import Metal
import MetalKit
import OpenSkyEngineTesting
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
@MainActor
struct RendererWallClockTests {
    private func makeSession(clock: ManualWallClock) throws -> GameSession {
        let device = try #require(ShadowSceneFixture.device)
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: 64, height: 64), device: device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        return try GameSession(
            view: view,
            shaderLibrary: ShaderLibraryFixture.library(device: device),
            wallClock: clock
        )
    }

    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    func gameClockAdvancesByTheManualStepTimesTimescale() throws {
        let clock = ManualWallClock(now: 100)
        let gameSession = try makeSession(clock: clock)
        gameSession.clockSteps.gameClock = GameClock(totalGameSeconds: 0)
        // Smoothing averages one step with its starting history; this test checks the scale.
        gameSession.gameTime.frameClock.smoothing = nil

        gameSession.clockSteps.advanceGameClockFromWallClock()
        clock.advance(by: 0.05)
        gameSession.clockSteps.advanceGameClockFromWallClock()

        let expected = 0.05 * Double(GameClock.defaultTimescale)
        #expect(abs(gameSession.clockSteps.gameClock.totalGameSeconds - expected) < 1e-6)
    }

    /// The frame's time is known before the world tick, which still advances by all of it.
    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    func theFrameTimeIsReadWithoutAdvancingTheWorldClock() throws {
        let clock = ManualWallClock(now: 100)
        let gameSession = try makeSession(clock: clock)
        gameSession.worldSimClock.smoothing = nil
        gameSession.clockSteps.updateWorldSimFromWallClock()
        clock.advance(by: 0.05)

        gameSession.clockSteps.measureFrameTime()

        #expect(abs(gameSession.frameSeconds - 0.05) < 1e-6)
        let tick = gameSession.worldSimClock.advance(to: clock.now, paused: false)
        #expect(tick == gameSession.frameSeconds)

        clock.advance(by: 0.05)
        gameSession.worldTimeScale = 0.5
        gameSession.clockSteps.measureFrameTime()
        #expect(abs(gameSession.frameSeconds - 0.025) < 1e-6, "slow motion shortens it")
        gameSession.clockSteps.updateWorldSimFromWallClock()
        #expect(abs(gameSession.tickRealSeconds - 0.05) < 1e-6, "script waits count this")
    }

    @Test(.enabled(if: ShadowSceneFixture.hasMetal4Device))
    func pausedRendererIgnoresTheManualStep() throws {
        let clock = ManualWallClock()
        let gameSession = try makeSession(clock: clock)
        let renderer = gameSession.renderer
        renderer.updateAnimationsFromWallClock()
        gameSession.worldSimPaused = true
        clock.advance(by: 0.05)
        // A frame adopts the session's pause before it steps the animations.
        renderer.adoptFrameInput(gameSession.frameInput)

        #expect(renderer.updateAnimationsFromWallClock() == 0)
        gameSession.worldSimPaused = false
        clock.advance(by: 0.02)
        renderer.adoptFrameInput(gameSession.frameInput)
        #expect(abs(renderer.updateAnimationsFromWallClock() - 0.02) < 1e-6)
    }
}
