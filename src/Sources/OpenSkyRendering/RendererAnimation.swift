// Per-frame actor animation clock + measured palette refresh.

import Foundation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyRenderCore
import simd

extension Renderer {
    /// `frameTime` is the frame's real length, which decides whether trees move; nil takes
    /// `deltaTime`.
    public func updateAnimations(deltaTime: Float, frameTime: Float? = nil) {
        animationTime += max(deltaTime, 0)
        if !frameInput.isSceneComplex {
            treeClock.advance(worldTime: deltaTime, frameTime: frameTime ?? deltaTime)
        }
        shadowSun.advance(seconds: frameTime ?? deltaTime)
        skyClouds?.drift.advance(
            seconds: deltaTime, velocities: frameInput.weather?.cloudVelocities ?? []
        )
        followLightNodes()
        stepLightAnimations(by: deltaTime)
        let started = DispatchTime.now().uptimeNanoseconds
        var bounds: [UInt32: BoundingSphere] = [:]
        let sceneBones = if actorAnimationsEnabled {
            scene.updateAnimations(at: animationTime, bounds: &bounds)
                + effects.scene.updateAnimations(at: animationTime, bounds: &bounds)
        } else {
            scene.resetAnimationsToBindPose() + effects.scene.resetAnimationsToBindPose()
        }
        actorPoseBounds = bounds
        // The simulation steps the player's animation; this only publishes the pose and
        // honours the same A/B toggle (SkinnedPosePlayback.swift).
        lastAnimationUpdatedBoneCount = sceneBones
            + (frameInput.rigs.body?.publishAnimation(enabled: actorAnimationsEnabled) ?? 0)
            + (frameInput.rigs.arms?.publishAnimation(enabled: actorAnimationsEnabled) ?? 0)
            + (effects.bookModel.rig?.publishAnimation(enabled: actorAnimationsEnabled) ?? 0)
        lastAnimationUpdateMS =
            Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
    }

    /// A light that moves with its model's animation reaches other draws than before.
    func followLightNodes() {
        guard scene.lights.followNodes() else { return }
        lightFrame.picks.removeAll(keepingCapacity: true)
    }

    func stepLightAnimations(by seconds: Float) {
        guard lightAnimationEnabled else { return }
        lightFrame.animations.advance(
            scene.pointLights + transientPointLights, by: seconds,
            player: frameInput.playerPosition ?? frameInput.view.position
        )
    }

    /// Nil while the player's setting keeps every light steady.
    var activeLightAnimations: LightAnimationState? {
        lightAnimationEnabled ? lightFrame.animations : nil
    }

    @discardableResult
    func updateAnimationsFromWallClock() -> Float {
        // Returned delta also drives particles + precipitation this frame, so a
        // paused (zero) delta freezes all three together.
        let frameTime = animationClock.advance(to: wallClock.now, paused: frameInput.isPaused)
        let delta = frameTime * frameInput.timeScale
        updateAnimations(deltaTime: delta, frameTime: frameTime)
        return delta
    }

    func updateParticles(deltaTime: Float) {
        guard particlesEnabled, !particlesFrozen else { return }
        let playbacks = scene.particles + effects.particles
        particleBands.keep(playbacks)
        let viewer = frameInput.view.position
        let emitters = playbacks.map(\.masterEmitter)
        let shares = MasterParticleEmitters.shares(emitters, viewer: viewer)
        // Every live particle counts toward the game's budget.
        let density = VisualEffectRuntime.particleDensity(
            liveCount: emitters.reduce(0) { $0 + $1.live }
        ) * particleEmissionScale
        let detailPerUnit = sceneReferenceFades.objectDetailPerUnit(
            cameraFactor: ReferenceFadeDistances.cameraFactor(fovYRadians: frameInput.fovYRadians)
        )
        for (index, playback) in playbacks.enumerated() {
            guard
                let step = particleBands.step(
                    of: playback, at: emitters[index].position,
                    viewer: viewer, deltaTime: deltaTime
                )
            else { continue }
            playback.advance(
                deltaTime: step,
                wind: frameInput.wind,
                emissionScale: shares[index] * density,
                detail: simd_distance(emitters[index].position, viewer) * detailPerUnit
            )
        }
    }

    public func seekParticles(to time: Float) {
        guard particlesEnabled else { return }
        for playback in scene.particles {
            playback.seek(
                to: time,
                wind: frameInput.wind,
                emissionScale: particleEmissionScale
            )
        }
    }
}

extension Renderer {
    /// How many particle systems stepped in each band, by band name.
    public var particleBandCounts: [String: Int] {
        particleBands.bandCounts.reduce(into: [:]) { $0[$1.key.name] = $1.value }
    }
}
