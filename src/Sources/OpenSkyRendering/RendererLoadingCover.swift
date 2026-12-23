// The loading screen's 3D object. While a cover is set, the scene pass draws
// only the `.loadingCover` layer, its own particle systems, and the
// screen-space layers, so the world behind it never shows. See
// docs/skyrim/ui/loading-screens.md.

import Metal
public import OpenSkyRenderCore

/// A camera of the cover's own, which replaces the player's view while the cover shows.
nonisolated public struct LoadingCoverCamera: Sendable {
    public var view: FreeFlyCamera
    public var horizontalFieldOfView: Float
    public var clipPlanes: CameraClipPlanes

    public init(
        view: FreeFlyCamera, horizontalFieldOfView: Float,
        clipPlanes: CameraClipPlanes = Renderer.worldClipPlanes
    ) {
        self.view = view
        self.horizontalFieldOfView = horizontalFieldOfView
        self.clipPlanes = clipPlanes
    }
}

/// Everything a cover draws in place of the world. With a camera, the cover is a scene
/// in its own space: only its own point lights light it and only its models cast.
public struct LoadingCoverScene {
    public var placements: [RenderPlacement]
    public var particles: [ParticlePlayback]
    public var pointLights: [RenderPointLight]
    public var lighting: RenderLighting?
    public var camera: LoadingCoverCamera?
    /// Replaces the world's image space, its modifiers and the screen fade while it shows.
    public var imageSpace: ImageSpaceParameters?

    public init(
        placements: [RenderPlacement], particles: [ParticlePlayback] = [],
        pointLights: [RenderPointLight] = [], lighting: RenderLighting? = nil,
        camera: LoadingCoverCamera? = nil, imageSpace: ImageSpaceParameters? = nil
    ) {
        self.placements = placements
        self.particles = particles
        self.pointLights = pointLights
        self.lighting = lighting
        self.camera = camera
        self.imageSpace = imageSpace
    }
}

extension Renderer {
    /// Shows `placements` and `particles` in place of the world, or the world again
    /// for nil. An empty list is a dark screen with only the overlay. `lighting` is
    /// the cover's own light; without it the cover keeps the world's sun and ambient.
    public func setLoadingCover(
        _ placements: [RenderPlacement]?,
        particles: [ParticlePlayback] = [],
        lighting: RenderLighting? = nil
    ) throws {
        try setLoadingScene(placements.map {
            LoadingCoverScene(placements: $0, particles: particles, lighting: lighting)
        })
    }

    /// Shows `cover` in place of the world, or the world again for nil.
    public func setLoadingScene(_ cover: LoadingCoverScene?) throws {
        let next = cover.map {
            RenderScene(
                instances: $0.placements, lighting: $0.lighting, pointLights: $0.pointLights,
                particles: $0.particles
            )
        }
        effects.loadingCoverCamera = cover?.camera
        effects.loadingCoverImageSpace = cover?.imageSpace
        if startsNewScene(next) {
            effects.loadingCoverSeconds = 0
        }
        if (next == nil) != (effects.loadingCover == nil) {
            upscale.pendingReset = .loadingScreen
        }
        let retiring = effects.loadingCover?.residencyAllocations ?? []
        effects.loadingCover = next
        if let next {
            try growRings(
                drawCount: scene.drawCount + rigDrawCount + effects.scene.drawCount,
                instanceCount: scene.instanceCount + rigInstanceCount + effects.scene.instanceCount
            )
            let added = next.residencyAllocations
            if !added.isEmpty {
                residencySet.addAllocations(added)
                residencySet.commit()
            }
        }
        retireAllocations(retiring)
    }

    /// Each scene builds its own particle systems, so new systems mean a new scene.
    private func startsNewScene(_ next: RenderScene?) -> Bool {
        guard let next, let current = effects.loadingCover else { return true }
        return next.particles.first !== current.particles.first
    }

    /// The near and far planes of this frame's camera.
    var clipPlanes: CameraClipPlanes {
        guard effects.loadingCover != nil, let camera = effects.loadingCoverCamera else {
            return Self.worldClipPlanes
        }
        return camera.clipPlanes
    }

    /// The cover's light while a cover with its own light shows, else the camera room's,
    /// else the loaded cell's.
    var activeLighting: RenderLighting? {
        effects.loadingCover?.lighting ?? sceneLighting.flatMap { frameInput.roomLighting ?? $0 }
    }

    /// The loaded cell's light; none on the world map, which the weather lights.
    var sceneLighting: RenderLighting? {
        frameInput.showsWorldMapSky ? nil : scene.lighting
    }

    /// Whether the weather's sky draws: a scene with a sky, or the world map.
    var drawsWeatherSky: Bool {
        scene.sky != nil || frameInput.showsWorldMapSky
    }

    /// The light a script's fog override was taken from: the cell's, not the room's.
    var baseLighting: RenderLighting? {
        effects.loadingCover?.lighting ?? sceneLighting
    }

    /// The cover's lights while a cover shows, else the loaded scene's.
    var activePointLights: [RenderPointLight] {
        effects.loadingCover?.pointLights ?? scene.pointLights
    }

    /// This frame's image space: the cover's own while a cover with one shows, else the
    /// world's. A loading screen draws over the screen fade, so it leaves the fade out.
    var activeImageSpace: ImageSpaceParameters {
        guard effects.loadingCover != nil else { return frameInput.imageSpace.current }
        return effects.loadingCoverImageSpace
            ?? frameInput.imageSpace.current(withScreenFade: false)
    }

    /// The cover's camera replaces the player's view and field of view.
    func applyLoadingCoverCamera(to input: inout RenderFrameInput) {
        guard effects.loadingCover != nil, let camera = effects.loadingCoverCamera else { return }
        input.view = camera.view
        input.actorCameraScene = nil
        input.horizontalFOVRadians = camera.horizontalFieldOfView
    }

    /// The cover's systems while a cover shows, else the world's and the effects'.
    var activeParticles: [ParticlePlayback] {
        effects.loadingCover?.particles ?? scene.particles + effects.particles
    }

    /// The layer the active particle systems draw under.
    var activeParticleLayer: RenderLayer {
        effects.loadingCover == nil ? .particles : .loadingCover
    }

    /// The cover's systems run on wall time, because the menu over them pauses the world.
    func advanceLoadingCoverParticles(deltaTime: Float) {
        effects.loadingCoverSeconds += deltaTime
        guard particlesEnabled, !particlesFrozen, let cover = effects.loadingCover else { return }
        for playback in cover.particles {
            playback.advance(
                deltaTime: deltaTime, wind: .calm, emissionScale: particleEmissionScale
            )
        }
    }

    func advanceLoadingCoverParticlesFromWallClock() {
        let delta = effects.loadingCoverClock.advance(to: wallClock.now, paused: false)
        advanceLoadingCoverParticles(deltaTime: delta)
    }
}
