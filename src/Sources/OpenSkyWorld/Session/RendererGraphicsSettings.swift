// The GPU features the player settings ask for. The launcher's Graphics page and the
// the rendering performance readout write the same settings.

#if os(iOS)
    import Darwin
#endif
public import Metal
public import OpenSkyCells
public import OpenSkyGameData
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyWorldInterface

extension RenderScale {
    public init(store: PlayerSettingsStore) {
        self.init(settingIndex: Int(store.value(.renderScale)))
    }
}

extension UpscalerKind {
    public init(store: PlayerSettingsStore) {
        self.init(settingIndex: Int(store.value(.upscaler)))
    }
}

extension PostEffectSettings {
    public init(store: PlayerSettingsStore) {
        self.init()
        ambientOcclusion = store.bool(.ambientOcclusion)
        volumetricLight = store.bool(.volumetricLight)
        depthOfField = store.bool(.depthOfField)
        imageFlare = store.bool(.imageFlare)
        fxaa = store.bool(.fxaa)
        indirectLight = store.bool(.indirectLight)
        snowSubsurface = store.bool(.snowSubsurface)
        snowSparkles = store.bool(.snowSparkles)
        reflections = store.bool(.screenSpaceReflections)
        let quality = store.value(.volumetricQuality)
        volumetricQuality = quality.isFinite ? Int(min(max(quality, 0), 2)) : 1
        let radial = store.value(.radialBlurLevel)
        radialBlurLevel = radial.isFinite ? Int(min(max(radial, 0), 2)) : 2
    }
}

extension GameSession {
    /// The renderer's GPU features, and the tone mapping the frame input carries.
    public func applyGraphicsSettings(_ store: PlayerSettingsStore) {
        GraphicsSteps(session: self).apply(store)
    }

    struct GraphicsSteps {
        let session: GameSession

        func apply(_ store: PlayerSettingsStore) {
            session.renderer.applyGraphicsSettings(store)
            session.imageSpace.toneMapping.enabled = store.bool(.toneMapping)
            session.motion.magnetism.isEnabled = store.bool(.meleeMagnetism)
        }
    }
}

extension Renderer {
    public func applyGraphicsSettings(_ store: PlayerSettingsStore) {
        gpuCullingEnabled = store.bool(.gpuCulling)
        roomCullingEnabled = store.bool(.roomCulling)
        textureStreaming.enabled = store.bool(.textureStreaming)
        textureStreaming.budgetBytes = Self.textureBudgetBytes(store: store, device: device)
        rayTracedShadows.enabled = store.bool(.rayTracedShadows)
        let upscale = RenderScale.resolve(
            RenderScale(store: store), upscaler: UpscalerKind(store: store),
            temporalAntiAliasing: store.bool(.temporalAntiAliasing)
        )
        renderScale = upscale.scale
        upscaler = upscale.upscaler
        frameInterpolationEnabled = store.bool(.frameInterpolation)
        meshShaderGrassEnabled = store.bool(.meshShaderGrass)
        waterDepth.enabled = store.bool(.waterDepth)
        waterDepth.screenSpaceReflections = store.bool(.screenSpaceReflections)
        terrainNormalMapsEnabled = store.bool(.terrainNormalMaps)
        waterCubeMapsEnabled = store.bool(.waterCubeMaps)
        displayHeadroom.enabled = store.bool(.hdrDisplay)
        shadingTerms = store.surfaceShadingTerms
        lightAnimationEnabled = store.bool(.lightAnimation)
        characterLightEnabled = store.bool(.characterLight)
        pointLightShadowsEnabled = store.bool(.shadowLights)
        particleSortingEnabled = store.bool(.particleSorting)
        referenceFades = ReferenceFadeDistances(
            actors: store.value(.fadeActors), items: store.value(.fadeItems),
            objects: store.value(.fadeObjects), gridsToLoad: Float(store.value(.gridsToLoad))
        )
        precipitationOcclusionEnabled = store.bool(.precipitationOcclusion)
        postEffects = PostEffectSettings(store: store)
        surfaceFeatures.improvedSnow = store.bool(.improvedSnow)
        surfaceFeatures.projectedTextures = store.bool(.projectedTextures)
        let focus = store.value(.focusShadows)
        focusShadowCount = focus.isFinite ? Int(min(max(focus, 0), 4)) : 0
        if let grass = GrassRenderPolicy.drawDistance(fadeStart: store.value(.grassFadeStart)) {
            grassDrawDistance = grass
        }
        shadowSettings = ShadowSettings(
            distance: store.value(.shadowDistance), resolution: store.value(.shadowMapResolution)
        )
        meshLODDistances = MeshLODDistances(
            level1: store.value(.meshLODLevel1), level2: store.value(.meshLODLevel2),
            shadowDistance: shadowSettings.distance ?? PointShadowMath.outdoorShadowDistance
        )
        let caps = PlayerSettingsCatalog.frameRateCapOptions
        frameRateCap = caps[min(max(Int(store.value(.frameRateCap)), 0), caps.count - 1)]
    }

    /// Automatic reads the device now, so it counts what is already allocated.
    public static func textureBudgetBytes(
        store: PlayerSettingsStore,
        device: (any MTLDevice)? = nil
    ) -> Int {
        let device = device ?? MTLCreateSystemDefaultDevice()
        return TextureBudget.bytes(
            choice: Int(store.value(.textureBudget)),
            workingSetBytes: device?.recommendedMaxWorkingSetSize ?? 0,
            allocatedBytes: UInt64(device?.currentAllocatedSize ?? 0),
            availableBytes: availableMemory
        )
    }

    /// What the app can still take before iOS ends it. A Mac has no such limit.
    private static var availableMemory: UInt64 {
        #if os(iOS)
            UInt64(os_proc_available_memory())
        #else
            .max
        #endif
    }

    /// Streams the textures of the cells `runner` builds from now on.
    public func attachTextureStreaming(to runner: any CellBuildRunning) {
        guard let runner = runner as? SerialCellBuildRunner else { return }
        runner.attachTextureStreaming(textureStreaming.mailbox)
        textureStreaming.reader = runner
    }
}
