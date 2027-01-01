public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPerceptionInterface
public import OpenSkyWorldState

/// Clock, conditions, packages, cell, physics, and the renderer's poses.
public struct PapyrusSessionNatives {
    /// The clock the five time globals project from, as every other `GlobalResolution` does.
    public var clockSource: (() -> GameClock?)?
    /// Seconds of real time since the session started, for `Utility.GetCurrentRealTime`.
    /// The shell passes it in, so a test can fix the time.
    public var realTimeSource: (() -> Double)?
    /// Picks the log entry a stage runs, and answers the condition-twin natives.
    /// Nil runs every log entry.
    public var conditionEvaluator: (() -> ConditionEvaluator)?
    /// For `GetCurrentLocation`, `GetParentCell`, and `GetWorldSpace`.
    public var conditionData: (() -> ConditionDataResolution)?
    /// The PACK an actor runs now, as a load-order FormID, for `GetCurrentPackage`.
    public var currentPackage: ((ReferenceKey) -> FormID?)?
    /// A PACK's `PKCU` template, for `Package.GetTemplate`.
    public var packageTemplate: ((FormID) -> FormID?)?
    /// Changes a cell's fog; false when the cell is not the loaded interior.
    public var cellFog: ((FormID, PapyrusFogChange) -> Bool)?
    /// The encounter level of a reference's place at a difficulty of 0 to 3.
    public var encounterLevel: ((ReferenceKey, Int32) -> Int32?)?
    /// The level a leveled lock scales by: its own zone's, else its cell's, else the player's.
    public var lockEncounterLevel: ((ReferenceKey) -> Int?)?
    /// Kilograms of a body Havok moves, or nil when none does.
    public var havokMass: ((ReferenceKey) -> Float?)?
    /// Hands the drawn pose of every moving reference to the renderer, after each change.
    public var publishTranslationPoses: (([ReferenceKey: ReferenceTransformOverride]) -> Void)?
    /// Whether a cell has a change it is not built with yet.
    public var awaitsRebuild: ((CellSceneLocation) -> Bool)?
    /// The unit direction from the player toward the sun; nil indoors or while it is down.
    public var towardSun: (() -> SIMD3<Float>?)?
    /// Where the player's eyes are and the unit direction they look in.
    public var playerView: (() -> PapyrusPlayerView?)?
    /// What the sun-gaze test reads; nil while there is no sun or no player.
    public var sunGazeSky: (() -> PapyrusSunGazeSky?)?
    /// `Weather.GetSkyMode`: 0 no sky, 1 interior, 2 sky dome only, 3 full sky.
    public var skyMode: (() -> Int32)?
    /// The VMAD scripts of an item's base record, for `OnEquipped` and `OnRead`.
    public var itemScripts: ((ReferenceKey) -> [AttachedScript])?
    /// The load order's persistent references with scripts, loaded or not.
    public var persistentReferences: (() -> [RuntimeReferenceEntry])?
    /// The shared roller's script changes; nil in a session without leveled lists.
    public var leveledEdits: (() -> LeveledScriptEdits?)?

    public init() {}
}

/// What a script changed in the story that the session reacts to.
public struct PapyrusStoryNatives {
    /// A script started a quest, after its start-up stage: begin-on-start scenes start.
    public var questStarted: ((FormID) -> Void)?
    /// A stage item's Fail Quest flag failed a quest.
    public var questFailed: ((FormID) -> Void)?
    /// `SetDoingFavor` changed an actor's favour state: true on entry, false on exit.
    public var favorStateChanged: ((ReferenceKey, Bool) -> Void)?

    public init() {}
}

/// The player's eye.
nonisolated public struct PapyrusPlayerView: Equatable, Sendable {
    public let eye: SIMD3<Float>

    public init(eye: SIMD3<Float>) {
        self.eye = eye
    }
}

/// The facts `Game.IsPlayerSungazing` tests, read once a player update.
nonisolated public struct PapyrusSunGazeSky: Equatable, Sendable {
    /// The unit direction from the player toward the sun.
    public var towardSun: SIMD3<Float>
    /// The character's facing from its heading and pitch, not the camera's.
    public var facing: SIMD3<Float>
    public var isFullSky: Bool
    /// The hour is from the climate's sunrise begin to its sunset end, both included.
    public var isSunHours: Bool
    /// 0 to 1: how much of the sun disc shows, faded in.
    public var sunVisibility: Float

    public init(
        towardSun: SIMD3<Float>, facing: SIMD3<Float>, isFullSky: Bool, isSunHours: Bool,
        sunVisibility: Float
    ) {
        self.towardSun = towardSun
        self.facing = facing
        self.isFullSky = isFullSky
        self.isSunHours = isSunHours
        self.sunVisibility = sunVisibility
    }
}
