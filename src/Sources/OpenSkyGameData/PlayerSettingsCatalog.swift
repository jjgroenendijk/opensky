// Every player setting with its default and range. Vanilla rows keep the menu
// order measured with `openskycli menu system`; a row no engine system reads
// yet is marked not applied. See docs/opensky/core/settings.md.

import Foundation

nonisolated public struct PlayerSettingsCatalog: Sendable {
    public let definitions: [PlayerSettingDefinition]
    /// The install's `[AudioMenu]` slots, which give the category rows their start.
    public let audioMenuSlots: AudioMenuSlots
    /// `fMaxSubtitleDistance:Interface`, in units.
    public let maximumSubtitleDistance: Float
    /// The sound categories behind the category rows, in menu order.
    public let audioCategories: [AudioMenuCategory]
    private let index: [PlayerSettingID: Int]

    /// The game's default for `fMaxSubtitleDistance`.
    public static let vanillaSubtitleDistance: Float = 1250

    public init(
        definitions: [PlayerSettingDefinition], audioCategories: [AudioMenuCategory],
        audioMenuSlots: AudioMenuSlots = AudioMenuSlots(),
        maximumSubtitleDistance: Float = Self.vanillaSubtitleDistance
    ) {
        self.definitions = definitions
        self.audioCategories = audioCategories
        self.audioMenuSlots = audioMenuSlots
        self.maximumSubtitleDistance = maximumSubtitleDistance
        var index: [PlayerSettingID: Int] = [:]
        for (position, definition) in definitions.enumerated() where index[definition.id] == nil {
            index[definition.id] = position
        }
        self.index = index
    }

    public func definition(_ id: PlayerSettingID) -> PlayerSettingDefinition? {
        index[id].map { definitions[$0] }
    }

    public func definitions(in group: PlayerSettingGroup) -> [PlayerSettingDefinition] {
        definitions.filter { $0.group == group }
    }

    /// The keys of the sound category rows, in menu order.
    public var audioCategoryKeys: [String] {
        definitions.compactMap(\.id.soundCategoryKey)
    }

    /// A copy whose sound category rows are `categories`, after Master and in their order.
    public func withAudioCategories(_ categories: [AudioMenuCategory]) -> PlayerSettingsCatalog {
        let others = definitions.filter { $0.id.soundCategoryKey == nil }
        let master = others.firstIndex { $0.id == .masterVolume }.map { $0 + 1 } ?? others.count
        return PlayerSettingsCatalog(
            definitions: Array(others[..<master]) + categories.map(Self.categoryRow)
                + Array(others[master...]),
            audioCategories: categories,
            audioMenuSlots: audioMenuSlots,
            maximumSubtitleDistance: maximumSubtitleDistance
        )
    }

    private static func categoryRow(_ category: AudioMenuCategory) -> PlayerSettingDefinition {
        row(
            (PlayerSettingID.categoryVolume(category.key).rawValue, .audio), unit, category.title,
            category.defaultValue, applied: true
        )
    }

    /// Difficulty options in menu order. Level 2, Normal (Adept), is the default.
    static let difficultyOptions = [
        "$Very Easy", "$Easy", "$Normal", "$Hard", "$Very Hard", "$Legendary"
    ]

    static let saveOnPauseOptions = [
        "$5 Mins", "$10 Mins", "$15 Mins", "$30 Mins", "$45 Mins", "$60 Mins", "$Disabled"
    ]

    /// Settings stored as text rather than as a number.
    public static let textSettingIDs: Set<PlayerSettingID> = [.assetOptimisationFolder]

    /// Rows whose value belongs to the running game, so the save keeps it and the
    /// settings file never does.
    static let gameOwnedIDs: Set<PlayerSettingID> = [.survivalMode]

    public static let vanilla = PlayerSettingsCatalog(
        definitions: gameplay + display + audio + opensky + SurfaceShadingSetting.definitions
            + LoadingOptimisationSetting.definitions
            + GraphicsOptions.definitions,
        audioCategories: AudioMenuCategory.vanilla
    )

    static let unit = PlayerSettingKind.slider(range: 0 ... 1, step: 0.05)

    static func row(
        _ key: (id: String, group: PlayerSettingGroup), _ kind: PlayerSettingKind,
        _ title: String, _ value: Double, applied: Bool = false
    ) -> PlayerSettingDefinition {
        PlayerSettingDefinition(
            id: PlayerSettingID(key.id), group: key.group, kind: kind, title: title,
            defaultValue: value, isApplied: applied
        )
    }

    private static let gameplay: [PlayerSettingDefinition] = [
        row(("gameplay.invertY", .gameplay), .toggle, "$Invert Y", 0, applied: true),
        row(("gameplay.lookSensitivity", .gameplay), unit, "$Look Sensitivity", 0.5, applied: true),
        row(("gameplay.vibration", .gameplay), .toggle, "$Vibration", 1, applied: true),
        row(("gameplay.controller", .gameplay), .toggle, "$360 Controller", 1, applied: true),
        row(
            ("gameplay.missingCreationsCheck", .gameplay),
            .toggle,
            "$SaveGameMissingCreationsCheck",
            1
        ),
        row(("gameplay.survivalMode", .gameplay), .toggle, "$Survival Mode", 0, applied: true),
        row(
            ("gameplay.difficulty", .gameplay),
            .choice(options: difficultyOptions),
            "$Difficulty",
            2,
            applied: true
        ),
        row(
            ("gameplay.showFloatingMarkers", .gameplay),
            .toggle,
            "$Show Floating Markers",
            1,
            applied: true
        ),
        row(("gameplay.saveOnRest", .gameplay), .toggle, "$Save on Rest", 1, applied: true),
        row(("gameplay.saveOnWait", .gameplay), .toggle, "$Save on Wait", 1, applied: true),
        row(("gameplay.saveOnTravel", .gameplay), .toggle, "$Save on Travel", 1, applied: true),
        row(
            ("gameplay.saveOnPause", .gameplay),
            .choice(options: saveOnPauseOptions),
            "$Save on Pause",
            6,
            applied: true
        ),
        row(("gameplay.useKinect", .gameplay), .toggle, "$Use Kinect Commands", 0)
    ]

    private static let display: [PlayerSettingDefinition] = [
        row(("display.brightness", .display), unit, "$Brightness", 0.5),
        row(("display.hudOpacity", .display), unit, "$HUD Opacity", 1, applied: true),
        row(("display.actorFade", .display), unit, "$Actor Fade", 0.5),
        row(("display.itemFade", .display), unit, "$Item Fade", 0.5),
        row(("display.objectFade", .display), unit, "$Object Fade", 0.5),
        row(("display.grassFade", .display), unit, "$Grass Fade", 0.5),
        row(("display.shadowFade", .display), unit, "$Shadow Fade", 0.5),
        row(("display.lightFade", .display), unit, "$Light Fade", 0.5),
        row(("display.specularityFade", .display), unit, "$Specularity Fade", 0.5),
        row(("display.treeLODFade", .display), unit, "$Tree LOD Fade", 0.5),
        row(("display.crosshair", .display), .toggle, "$Crosshair", 1, applied: true),
        row(
            ("display.dialogueSubtitles", .display),
            .toggle,
            "$Dialogue Subtitles",
            0,
            applied: true
        ),
        row(
            ("display.generalSubtitles", .display),
            .toggle,
            "$General Subtitles",
            0,
            applied: true
        ),
        row(("display.ddofIntensity", .display), unit, "$DDOF Intensity", 1)
    ]

    private static let audio: [PlayerSettingDefinition] =
        [row(("audio.master", .audio), unit, "$Master", 1, applied: true)]
            + AudioMenuCategory.vanilla.map(categoryRow)

    // Rows the vanilla pages do not have. The menu shows none of them.
}

nonisolated extension PlayerSettingsCatalog {
    /// The frame rate caps in menu order; 0 is no cap.
    public static let frameRateCapOptions = [0, 30, 60, 120]

    /// `Off` or `60 fps`.
    public static func frameRateCapTitle(_ cap: Int) -> String {
        cap == 0 ? "Off" : "\(cap) fps"
    }

    /// One switch per optimised asset kind; off reads that kind from the archives.
    /// Audio and animation have none: they are not optimised.
    static let assetKindRows = [
        ("textures", "Optimise textures"), ("meshes", "Optimise meshes"),
        ("collision", "Optimise collision")
    ].map { folder, title in
        row(("assetOptimisation.kind.\(folder)", .opensky), .toggle, title, 1, applied: true)
    }

    /// A format forced per texture group, in `TextureFormatChoice` raw-value order.
    static let textureFormatRows = [
        ("color", "Colour texture format"), ("normal", "Normal map format"),
        ("data", "Data map format")
    ].map { group, title in
        row(
            ("assetOptimisation.textureFormat.\(group)", .opensky),
            .choice(options: textureFormatOptions),
            title,
            0,
            applied: true
        )
    }

    /// In `RenderScale.percentOptions` order.
    public static let renderScaleOptions = ["Off", "50%", "59%", "67%", "75%", "85%", "100%"]

    /// In `UpscalerKind` raw-value order.
    public static let upscalerOptions = ["Temporal", "Spatial"]

    /// In `TextureQuality` raw-value order.
    static let textureQualityOptions = ["Original", "High", "Medium", "Low"]

    /// In `TextureFormatChoice` raw-value order.
    static let textureFormatOptions = [
        "Automatic", "Shipped", "ASTC 4x4", "ASTC 5x5", "ASTC 6x6", "ASTC 8x8"
    ]

    /// Ids a later version renamed. Old files are read with the new names.
    static let renamedIDs: [String: String] = [
        "assetCache.enabled": "assetOptimisation.enabled",
        "assetCache.folder": "assetOptimisation.folder",
        "assetCache.fastLoad": "assetOptimisation.directLoad.textures",
        "assetCache.fastMeshLoad": "assetOptimisation.directLoad.meshes",
        "assetCache.kind.textures": "assetOptimisation.kind.textures",
        "assetCache.kind.meshes": "assetOptimisation.kind.meshes",
        "assetCache.kind.collision": "assetOptimisation.kind.collision"
    ]
}

nonisolated extension PlayerSettingID {
    /// The optimised files folder. No value means the default folder.
    public static let assetOptimisationFolder = Self("assetOptimisation.folder")
    public static let assetOptimisationEnabled = Self("assetOptimisation.enabled")
    /// A `TextureQuality` raw value.
    public static let textureQuality = Self("assetOptimisation.textureQuality")
    /// Optimised files read straight into GPU memory during a cell build.
    public static let directGPULoading = Self("assetOptimisation.directLoad")
    public static let directGPULoadingTextures = Self("assetOptimisation.directLoad.textures")
    public static let directGPULoadingMeshes = Self("assetOptimisation.directLoad.meshes")
    public static let directGPULoadingAllDisks = Self("assetOptimisation.directLoad.allDisks")
    /// Pipelines load from the archive an earlier launch saved.
    public static let pipelineCacheEnabled = Self("pipelineCache.enabled")
    public static let parallelDecode = Self("loading.parallelDecode")
    /// The static scene culls in a compute pass; off culls it on the CPU.
    public static let gpuCulling = Self("rendering.gpuCulling")
    /// An interior draws only the rooms the camera sees through portals.
    public static let roomCulling = Self("rendering.roomCulling")
    /// Water reads the scene depth, so shallow water shows the ground below it.
    public static let waterDepth = Self("rendering.waterDepth")
    /// Water reflects the cube map its cell or worldspace names, as the game's cube map
    /// reflection option on.
    public static let waterCubeMaps = Self("rendering.waterCubeMaps")
    /// Terrain lighting follows the land textures' normal maps.
    public static let terrainNormalMaps = Self("rendering.terrainNormalMaps")
    /// A hit or a step shows its impact model: dust, sparks, or blood spray.
    public static let impactEffects = Self("rendering.impactEffects")
    /// A hit on the player splashes blood on the screen.
    public static let screenBlood = Self("rendering.screenBlood")
    /// Hits show blood, a kill can cut a head off, and effects marked Gory Visuals show their
    /// hit shader and art, as the game's `bDisableAllGore` off.
    public static let gore = Self("rendering.gore")
    /// The screen pulses while the player's health is low, as the game's `bLowHealthIModEnabled`.
    public static let lowHealthPulse = Self("rendering.lowHealthPulse")
    /// Distant land is built from the load order's `LAND` records, not the vanilla LOD files.
    public static let generatedTerrainLOD = Self("rendering.generatedTerrainLOD")
    /// A white rim and fill light on actors, as the game draws by default.
    public static let characterLight = Self("rendering.characterLight")
    /// One bounce of colour from nearby surfaces, off by default as in the game.
    public static let indirectLight = Self("rendering.indirectLight")
    /// Snow is blurred and its mid tones darkened, on by default as in the game.
    public static let snowSubsurface = Self("rendering.snowSubsurface")
    /// Placed lights flicker and pulse as their light records ask.
    public static let lightAnimation = Self("rendering.lightAnimation")
    /// Shadow-casting placed lights, such as torches in a dungeon, cast cube shadows.
    public static let shadowLights = Self("rendering.shadowLights")
    /// Blended particles and their systems draw far to near.
    public static let particleSorting = Self("rendering.particleSorting")
    /// The eye adapts to the scene brightness and the image space white point applies.
    public static let toneMapping = Self("rendering.toneMapping")
    /// On a display with headroom, the brightest scene colours go past the white of the HUD.
    public static let hdrDisplay = Self("rendering.hdrDisplay")
    /// The game's `[Decals] bDecals` and `[Display] uMaxDecals`.
    public static let decals = Self("graphics.bDecals")
    public static let decalLimit = Self("graphics.uMaxDecals")
    /// Large textures keep only the mip levels the camera needs.
    public static let textureStreaming = Self("rendering.textureStreaming")
    /// An index into `TextureBudget.choiceTitles`: 0 is Automatic.
    public static let textureBudget = Self("rendering.textureBudget")
    /// Traces sun shadows on GPUs with hardware ray tracing; ignored elsewhere.
    public static let rayTracedShadows = Self("rendering.rayTracedShadows")
    /// An index into `RenderScale.percentOptions`; 0 is off.
    public static let renderScale = Self("rendering.renderScale")
    /// An `UpscalerKind` raw value.
    public static let upscaler = Self("rendering.upscaler")
    /// Builds a MetalFX frame between real frames; runs only with the temporal upscaler.
    public static let frameInterpolation = Self("rendering.frameInterpolation")
    /// Draws grass with object and mesh shaders that cull meshlets on the GPU.
    public static let meshShaderGrass = Self("rendering.meshShaderGrass")
    public static let fullScreen = Self("window.fullScreen")
    /// The app opens the `openskycli game` socket at start (docs/opensky/tools/agent-control.md).
    public static let agentControl = Self("developer.agentControl")
    /// The console key shows the developer console window (docs/opensky/tools/game-console.md).
    public static let developerConsole = Self("developer.console")
    /// Records each frame's stage times to SQLite while a game runs
    /// (docs/opensky/tools/frame-profiler.md).
    public static let frameProfiler = Self("developer.frameProfiler")
    /// Actors blink on their own.
    public static let characterBlinking = Self("characters.blinking")
    /// Actors' eyes drift by the emotion they show.
    public static let characterEyeMovement = Self("characters.eyeMovement")
    /// A speaker's face shows the emotion of the line it says.
    public static let characterDialogueExpressions = Self("characters.dialogueExpressions")
    /// Actors turn their heads toward what they look at.
    public static let characterHeadTracking = Self("characters.headTracking")
    /// The Vampire Lord's cape moves as cloth (docs/skyrim/actors/cape-cloth.md).
    public static let characterCapeCloth = Self("characters.capeCloth")
    /// Traps, doors, and levers play their behaviour graph animations.
    public static let objectAnimation = Self("world.objectAnimation")
    /// The player and package actors sit in chairs and lie in beds.
    public static let furniture = Self("world.furniture")
    /// Holding Activate on a loose object or a dead body picks it up (docs/skyrim/physics/grab.md).
    public static let playerGrab = Self("world.playerGrab")
    /// The game's "grab the living" option, off by default.
    public static let grabLiving = Self("world.grabLiving")
    /// On foot, the view turns a little with the object under the crosshair.
    public static let meleeMagnetism = Self("world.meleeMagnetism")
    /// Jump flips a flying mount's target lock; off, the lock holds while Jump is held.
    public static let flyingMountLockToggle = Self("world.flyingMountLockToggle")
    /// NPCs and creatures run their own behaviour graphs.
    public static let actorGraphs = Self("characters.actorGraphs")
    /// Up to this many units from the camera an actor's graph steps every frame.
    public static let actorGraphFullRateDistance = Self("characters.actorGraphFullRateDistance")
    /// Past this many units from the camera an actor's graph stops stepping.
    public static let actorGraphDistance = Self("characters.actorGraphDistance")
    /// Confidence decides who flees, and Assistance brings allies into a fight.
    public static let combatTemperament = Self("combat.temperament")
    /// Fights use the game's advance, range, healing, shout, and flight settings.
    public static let combatGameSettings = Self("combat.gameSettings")
    /// An index into `PlayerSettingsCatalog.frameRateCapOptions`.
    public static let frameRateCap = Self("window.frameRateCap")

    /// The switch of one optimised asset kind, by its folder name.
    public static func assetKind(folder: String) -> Self {
        Self("assetOptimisation.kind.\(folder)")
    }

    /// The forced format of one texture group: `color`, `normal`, or `data`.
    public static func textureFormat(group: String) -> Self {
        Self("assetOptimisation.textureFormat.\(group)")
    }
}

nonisolated extension PlayerSettingsCatalog {
    static let characterRows: [PlayerSettingDefinition] = [
        row(("characters.blinking", .opensky), .toggle, "Blinking", 1, applied: true),
        row(("characters.eyeMovement", .opensky), .toggle, "Eye movement", 1, applied: true),
        row(
            ("characters.dialogueExpressions", .opensky),
            .toggle,
            "Dialogue expressions",
            1,
            applied: true
        ),
        row(("characters.headTracking", .opensky), .toggle, "Head tracking", 1, applied: true),
        row(("characters.capeCloth", .opensky), .toggle, "Cape cloth", 1, applied: true),
        row(("world.objectAnimation", .opensky), .toggle, "Animated objects", 1, applied: true),
        row(("world.furniture", .opensky), .toggle, "Sit in furniture", 1, applied: true),
        row(("world.playerGrab", .opensky), .toggle, "Grab objects", 1, applied: true),
        row(("world.grabLiving", .opensky), .toggle, "Grab living actors", 0, applied: true),
        row(("world.meleeMagnetism", .opensky), .toggle, "Melee magnetism", 1, applied: true),
        row(
            ("world.flyingMountLockToggle", .opensky),
            .toggle,
            "Dragon target lock toggles",
            1,
            applied: true
        ),
        row(
            ("combat.temperament", .opensky),
            .toggle,
            "Confidence and Assistance",
            1,
            applied: true
        ),
        row(
            ("combat.gameSettings", .opensky),
            .toggle,
            "Game combat settings",
            1,
            applied: true
        ),
        row(
            ("characters.actorGraphs", .opensky),
            .toggle,
            "Actor behaviour graphs",
            1,
            applied: true
        ),
        row(
            ("characters.actorGraphFullRateDistance", .opensky),
            .slider(range: 0 ... 8192, step: 256),
            "Full-rate graph distance",
            2048,
            applied: true
        ),
        row(
            ("characters.actorGraphDistance", .opensky),
            .slider(range: 0 ... 16384, step: 512),
            "Graph distance",
            6144,
            applied: true
        )
    ]
}
