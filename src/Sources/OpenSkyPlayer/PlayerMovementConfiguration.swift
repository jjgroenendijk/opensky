// Controller tuning, resolved once at setup, so the fixed step never reads game data.
// Each value names its source, so a readout can tell Skyrim.esm data from an OpenSky
// fallback. Walk and run come from GMSTs; sneak, sprint and swim from MOVT records
// (docs/skyrim/formats/records.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics

nonisolated public struct PlayerMovementConfiguration: Equatable, Sendable {
    public let walkSpeed: MovementSetting
    public let runSpeed: MovementSetting
    /// Sprint gait, `NPC_Sprinting_MT` forward run in vanilla.
    public let sprintSpeed: MovementSetting
    /// Sneak gait, `NPC_Sneaking_MT` forward run.
    public let sneakSpeed: MovementSetting
    /// Swim gait, `NPC_Swimming_MT` forward run.
    public let swimSpeed: MovementSetting
    public let stepHeight: MovementSetting
    /// Upward velocity a jump takes off at, derived from the jump height
    /// `fJumpHeightMin` states and the controller's own gravity.
    public let jumpTakeoffSpeed: MovementSetting
    /// The walk a fast travel trip is timed at, `NPC_Default_MT` forward walk.
    public let travelSpeed: MovementSetting
    /// `NPC_Default_MT` and `NPC_Sneaking_MT`, whose directional speeds slow a move to the
    /// side or back; nil moves at the forward speed in every direction.
    public var walkingTypeSpeeds: MovementType.Speeds?
    public var sneakingTypeSpeeds: MovementType.Speeds?
    /// `NPC_Swimming_MT`, whose run limits what a weak current adds.
    public var swimmingTypeSpeeds: MovementType.Speeds?
    /// The `MATT` materials whose edges climb as steps at any height.
    public var stairMaterials: Set<FormID> = []
    /// An edge higher than this above the feet is a wall, unless on a stair: a third more
    /// than the step height, without a long body's radius.
    public var stepReach: Float
    /// Whether the body takes the underside of a leaning face for a step, as every actor but
    /// the player does.
    public var climbsUndersides = false
    /// `fJumpFallVelocityMin`: an actor that falls faster cannot sprint, units per second.
    public var fastFallSpeed: Float = 700

    /// Sneak, sprint and swim default to ratios of walk and run, so a synthetic scene or
    /// benchmark still builds a full configuration. `resolve` sets every field.
    public init(
        walkSpeed: MovementSetting,
        runSpeed: MovementSetting,
        stepHeight: MovementSetting,
        sprintSpeed: MovementSetting? = nil,
        sneakSpeed: MovementSetting? = nil,
        swimSpeed: MovementSetting? = nil,
        jumpTakeoffSpeed: MovementSetting? = nil,
        travelSpeed: MovementSetting? = nil
    ) {
        self.walkSpeed = walkSpeed
        self.runSpeed = runSpeed
        self.stepHeight = stepHeight
        stepReach = stepHeight.value * Self.stepReachShare
        self.sprintSpeed = sprintSpeed
            ?? MovementSetting(value: runSpeed.value * 1.35, source: "derived from run speed")
        self.sneakSpeed = sneakSpeed
            ?? MovementSetting(value: walkSpeed.value * 0.5, source: "derived from walk speed")
        self.swimSpeed = swimSpeed
            ?? MovementSetting(value: walkSpeed.value, source: "derived from walk speed")
        self.jumpTakeoffSpeed = jumpTakeoffSpeed
            ?? MovementSetting(
                value: (2 * PhysicsStep.gravity * 76).squareRoot(),
                source: "fJumpHeightMin in Skyrim.esm over gravity"
            )
        self.travelSpeed = travelSpeed
            ?? MovementSetting(value: walkSpeed.value, source: "derived from walk speed")
    }

    /// An NPC walks at `NPC_Default_MT`'s forward walk, the player's travel walk, and keeps
    /// the other gaits (docs/skyrim/ai/navigation.md).
    public var forActors: PlayerMovementConfiguration {
        var actors = PlayerMovementConfiguration(
            walkSpeed: travelSpeed, runSpeed: runSpeed, stepHeight: stepHeight,
            sprintSpeed: sprintSpeed, sneakSpeed: sneakSpeed, swimSpeed: swimSpeed,
            jumpTakeoffSpeed: jumpTakeoffSpeed, travelSpeed: travelSpeed
        )
        actors.walkingTypeSpeeds = walkingTypeSpeeds
        actors.sneakingTypeSpeeds = sneakingTypeSpeeds
        actors.swimmingTypeSpeeds = swimmingTypeSpeeds
        actors.stairMaterials = stairMaterials
        actors.stepReach = stepReach
        actors.climbsUndersides = true
        actors.fastFallSpeed = fastFallSpeed
        return actors
    }

    /// The same tuning with another step height, for a body with its own step limit. A
    /// jump's height grows with the actor's scale, so its takeoff speed with the root.
    public func stepping(
        _ height: MovementSetting, scale: Float = 1
    ) -> PlayerMovementConfiguration {
        let jumpScale = scale.isFinite && scale > 0 ? scale.squareRoot() : 1
        var copy = PlayerMovementConfiguration(
            walkSpeed: walkSpeed, runSpeed: runSpeed, stepHeight: height,
            sprintSpeed: sprintSpeed, sneakSpeed: sneakSpeed, swimSpeed: swimSpeed,
            jumpTakeoffSpeed: MovementSetting(
                value: jumpTakeoffSpeed.value * jumpScale,
                source: jumpTakeoffSpeed.source
            ),
            travelSpeed: travelSpeed
        )
        copy.walkingTypeSpeeds = walkingTypeSpeeds
        copy.sneakingTypeSpeeds = sneakingTypeSpeeds
        copy.swimmingTypeSpeeds = swimmingTypeSpeeds
        copy.stairMaterials = stairMaterials
        copy.climbsUndersides = climbsUndersides
        copy.fastFallSpeed = fastFallSpeed
        return copy
    }

    /// The share of `gait`'s forward speed a move along `local` keeps, x to the right and
    /// y forward. Sprint and swim have one speed in every direction.
    public func directionShare(of gait: LocomotionGait, along local: SIMD2<Float>) -> Float {
        switch gait {
        case .walk: walkingTypeSpeeds?.directionShare(along: local, running: false) ?? 1
        case .run: walkingTypeSpeeds?.directionShare(along: local, running: true) ?? 1
        case .sneak: sneakingTypeSpeeds?.directionShare(along: local, running: false) ?? 1
        case .sprint, .swim: 1
        }
    }

    /// The forward run of the movement type an actor uses now, with its size and its speed
    /// multiplier. A type that is not known gives its gait's own speed.
    public func forwardRunSpeed(
        isSwimming: Bool, isSneaking: Bool, speeds: ActorMovementSpeeds, scale: Float = 1
    ) -> Float {
        let run = if isSwimming {
            swimmingTypeSpeeds?.forwardRun ?? swimSpeed.value
        } else if isSneaking {
            sneakingTypeSpeeds?.forwardRun ?? sneakSpeed.value
        } else {
            (speeds.speeds ?? walkingTypeSpeeds)?.forwardRun ?? runSpeed.value
        }
        return run * speeds.multiplier * scale
    }

    /// The step height at scale 1, a fixed value in the game's program, not a setting
    /// (docs/skyrim/physics/ground-and-water-contact.md#steps).
    public static let gameStepHeight: Float = 31

    /// How much higher than the step height a contact may be and still be a step.
    static let stepReachShare: Float = 4 / 3

    /// What the walk controller's collision needs to tell a step from a wall.
    public var stepRule: CapsuleStepRule {
        CapsuleStepRule(
            probeHeight: stepHeight.value, reach: stepReach, stairMaterials: stairMaterials,
            climbsUndersides: climbsUndersides
        )
    }

    /// An upright body's step height: the game's height times its scale, or 0.75 of its
    /// capsule radius when that is more.
    public static func uprightStepHeight(scale: Float, radius: Float) -> Float {
        max(gameStepHeight * scale, 0.75 * radius)
    }

    /// The fast travel walk speed, in units per second, when no movement type gives one.
    public static let fallbackTravelSpeed: Float = 80

    /// Historic explicit values for synthetic scenes, tests, and benchmarks.
    public static let synthetic = PlayerMovementConfiguration(
        walkSpeed: MovementSetting(value: 180, source: "OpenSky synthetic"),
        runSpeed: MovementSetting(value: 360, source: "OpenSky synthetic"),
        stepHeight: MovementSetting(value: 32, source: "OpenSky synthetic"),
        sprintSpeed: MovementSetting(value: 540, source: "OpenSky synthetic"),
        sneakSpeed: MovementSetting(value: 90, source: "OpenSky synthetic"),
        swimSpeed: MovementSetting(value: 180, source: "OpenSky synthetic"),
        jumpTakeoffSpeed: MovementSetting(
            value: (2 * PhysicsStep.gravity * 76).squareRoot(), source: "OpenSky synthetic"
        )
    )

    public static func resolve(
        store: GameSettingStore,
        movementTypes: MovementTypeStore = .empty
    ) -> PlayerMovementConfiguration {
        let run = float(
            editorID: "fMoveCharRunBase",
            store: store,
            fallback: (370, "engine default")
        )
        var configuration = PlayerMovementConfiguration(
            walkSpeed: float(
                editorID: "fMoveCharWalkBase",
                store: store,
                fallback: (100, "engine default")
            ),
            runSpeed: run,
            stepHeight: MovementSetting(
                value: Self.gameStepHeight,
                source: "the game's step height at scale 1"
            ),
            sprintSpeed: gait(
                editorID: MovementTypeStore.PlayerGait.sprinting,
                slot: .run,
                store: movementTypes,
                fallback: (run.value * 1.35, "OpenSky fallback (no NPC_Sprinting_MT)")
            ),
            // Sneak and swim take the walk slot: both are the slow gait of
            // their movement type, and OpenSky binds no separate "run while
            // sneaking" key for the fast one to belong to.
            sneakSpeed: gait(
                editorID: MovementTypeStore.PlayerGait.sneaking,
                slot: .walk,
                store: movementTypes,
                fallback: (run.value * 0.6, "OpenSky fallback (no NPC_Sneaking_MT)")
            ),
            swimSpeed: gait(
                editorID: MovementTypeStore.PlayerGait.swimming,
                slot: .walk,
                store: movementTypes,
                fallback: (run.value, "OpenSky fallback (no NPC_Swimming_MT)")
            ),
            jumpTakeoffSpeed: jumpTakeoff(store: store),
            travelSpeed: gait(
                editorID: MovementTypeStore.PlayerGait.walking,
                slot: .walk,
                store: movementTypes,
                fallback: (80, "OpenSky fallback (no NPC_Default_MT)")
            )
        )
        configuration.walkingTypeSpeeds = movementTypes
            .type(editorID: MovementTypeStore.PlayerGait.walking)?.speeds
        configuration.sneakingTypeSpeeds = movementTypes
            .type(editorID: MovementTypeStore.PlayerGait.sneaking)?.speeds
        configuration.swimmingTypeSpeeds = movementTypes
            .type(editorID: MovementTypeStore.PlayerGait.swimming)?.speeds
        configuration.fastFallSpeed = float(
            editorID: "fJumpFallVelocityMin", store: store, fallback: (700, "Skyrim.esm")
        ).value
        return configuration
    }

    /// Takeoff speed for the data's jump height. `fJumpHeightMin` is a height (76 in
    /// Skyrim.esm), so the speed is `sqrt(2 g h)` with the controller's own gravity.
    private static func jumpTakeoff(store: GameSettingStore) -> MovementSetting {
        let height = float(
            editorID: "fJumpHeightMin",
            store: store,
            fallback: (64, "engine default")
        )
        let speed = (2 * PhysicsStep.gravity * max(height.value, 0)).squareRoot()
        return MovementSetting(
            value: speed.isFinite ? speed : 0,
            source: "fJumpHeightMin \(height.value) [\(height.source)] over gravity"
        )
    }

    /// Which of a movement type's two forward speeds a gait reads.
    enum GaitSlot: String {
        case walk
        case run
    }

    static func gait(
        editorID: String,
        slot: GaitSlot,
        store: MovementTypeStore,
        fallback: (value: Float, source: String)
    ) -> MovementSetting {
        let speeds = store.forwardSpeeds(editorID: editorID)
        let value = slot == .walk ? speeds?.walk : speeds?.run
        guard let value, value.isFinite, value > 0 else {
            return MovementSetting(value: fallback.value, source: fallback.source)
        }
        return MovementSetting(
            value: value, source: "\(editorID) SPED forward \(slot.rawValue)"
        )
    }

    private static func float(
        editorID: String,
        store: GameSettingStore,
        fallback: (value: Float, source: String)
    ) -> MovementSetting {
        guard
            let resolved = store.setting(editorID: editorID),
            case let .float(value) = resolved.setting.value,
            value.isFinite,
            value > 0
        else {
            return MovementSetting(value: fallback.value, source: fallback.source)
        }
        return MovementSetting(value: value, source: resolved.sourcePlugin)
    }
}
