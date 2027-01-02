// The locomotion gate's world and graph. `LocomotionAcceptanceWorld` is ground as
// closed-form functions of x; `LocomotionAcceptanceFixture` is an eight-state graph
// wired to `LocomotionGraphNames`. Real-data half: `LocomotionAcceptanceRealDataTests`.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRenderCore
import simd

/// The synthetic terrain and water, west to east along +X. Slopes stay under
/// `WalkController.maximumSlopeDegrees` (47), so the capsule walks them.
///     x < 1600 flat z 0 | 1600-2000 rise to 144 | 2000-2300 plateau 144
///     2300-2500 fall to -56 | 2500-2900 basin -56, swim | 2900-3100 rise to 144
///     x > 3100 plateau 144 to the cell boundary
nonisolated enum LocomotionAcceptanceWorld {
    static let flatHeight: Float = 0
    static let plateauHeight: Float = 144
    static let basinHeight: Float = -56
    /// Water surface over the basin. 156 units above the floor, comfortably past the
    /// 0.7 submersion that starts a swim (89.6 units for a 128-unit body).
    static let waterSurface: Float = 100
    static let waterStartX: Float = 2350
    static let waterEndX: Float = 3050

    /// Ground height under a world XY.
    static func height(at position: SIMD2<Float>) -> Float {
        let x = position.x
        if x < 1600 {
            return flatHeight
        }
        if x < 2000 {
            return (x - 1600) * 0.36
        }
        if x < 2300 {
            return plateauHeight
        }
        if x < 2500 {
            return plateauHeight - (x - 2300)
        }
        if x < 2900 {
            return basinHeight
        }
        if x < 3100 {
            return basinHeight + (x - 2900)
        }
        return plateauHeight
    }

    /// The surface gradient, so the sampled normal is the real one for the
    /// slope the capsule is on rather than always straight up.
    static func gradient(at position: SIMD2<Float>) -> Float {
        let x = position.x
        if x >= 1600, x < 2000 {
            return 0.36
        }
        if x >= 2300, x < 2500 {
            return -1
        }
        if x >= 2900, x < 3100 {
            return 1
        }
        return 0
    }

    static func sampleGround(_ position: SIMD2<Float>) -> TerrainGroundSample? {
        let slope = gradient(at: position)
        let normal = simd_normalize(SIMD3<Float>(-slope, 0, 1))
        return TerrainGroundSample(height: height(at: position), normal: normal)
    }

    /// Still water over the wet stretch of the route, or nil where it is dry.
    static func sampleWater(_ position: SIMD3<Float>) -> WaterReading? {
        (waterStartX ... waterEndX).contains(position.x) ? WaterReading(surface: waterSurface) : nil
    }
}

/// The eight-state synthetic graph. Each state's static clip holds bone 1 at
/// its own translation, so the pose shows the state. Transitions are wildcards
/// on the bridge's events. `Run` is a gait with no event, so `moveStart` has a
/// plain transition to `Walk` and a higher-priority one to `Run` guarded by
/// `Speed >= 270`, the way vanilla ranks a conditioned transition first.
nonisolated enum LocomotionAcceptanceFixture {
    /// State ids, which are also the order the states are declared in.
    enum State: Int, CaseIterable {
        case idle = 0
        case walk = 1
        case run = 2
        case sprint = 3
        case jump = 4
        case land = 5
        case sneak = 6
        case swim = 7

        var name: String {
            switch self {
            case .idle: "Idle"
            case .walk: "Walk"
            case .run: "Run"
            case .sprint: "Sprint"
            case .jump: "Jump"
            case .land: "Land"
            case .sneak: "Sneak"
            case .swim: "Swim"
            }
        }

        /// Where the state's clip holds bone 1, so a pose identifies a state.
        var boneX: Float {
            Float(rawValue) * 10
        }
    }

    static let machineName = "LocomotionAcceptancePlayer"
    /// The speed at which `Walk` hands over to `Run`. Halfway between the
    /// synthetic walk (180) and run (360) gaits.
    static let runSpeedThreshold: Float = 270

    /// A fresh instance of the graph. Called once per perspective: the two
    /// instances share their declarations and nothing else, which is what lets
    /// the gate assert that first and third person reach the same states from
    /// the same input.
    static func instance() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = build(into: &table)
        return BehaviorFixture.instance(
            root: root,
            table: table,
            data: BehaviorFixture.graphData(variables: variables, events: events),
            clips: clips
        )
    }

    /// Every variable the bridge writes, plus the perspective flag it seeds.
    static let variables: [BehaviorVariableSpec] = [
        BehaviorVariableSpec(LocomotionGraphNames.speed, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.speedSampled, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.direction, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.turnDelta, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isSprinting, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isSneaking, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isInSneak, .int32, 0),
        BehaviorVariableSpec(LocomotionGraphNames.inJumpState, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.speedWalk, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.speedRun, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isFirstPerson, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isPlayer, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isPlayerInt, .int32, 0),
        BehaviorVariableSpec(LocomotionGraphNames.isNPC, .bool, 0),
        BehaviorVariableSpec(LocomotionGraphNames.timeDelta, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.velocityZ, .real, 0),
        BehaviorVariableSpec(LocomotionGraphNames.syncIdleLocomotion, .int32, 0),
        BehaviorVariableSpec(ActorStateGraphNames.headTracking, .bool, 0),
        BehaviorVariableSpec(ActorStateGraphNames.targetLocation, .vector4, 0),
        BehaviorVariableSpec(ActorStateGraphNames.cameraFromX, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.cameraFromY, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.cameraFromZ, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.pitch, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.sprintOK, .bool, 1),
        BehaviorVariableSpec(ActorStateGraphNames.wantBlock, .int32, 0),
        BehaviorVariableSpec(ActorStateGraphNames.wantCastLeft, .bool, 0),
        BehaviorVariableSpec(ActorStateGraphNames.wantCastRight, .bool, 0),
        BehaviorVariableSpec(ActorStateGraphNames.wantCastVoice, .bool, 0),
        BehaviorVariableSpec(ActorStateGraphNames.inCastState, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.rightHandEquipped, .int32, 0),
        BehaviorVariableSpec(ActorStateGraphNames.leftHandEquipped, .int32, 0),
        BehaviorVariableSpec(ActorStateGraphNames.isBeastRace, .bool, 0),
        BehaviorVariableSpec(ActorStateGraphNames.getUpType, .int32, 0),
        BehaviorVariableSpec(ActorStateGraphNames.weaponAdjust, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.attackPowerStartTime, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.attackIntroLength, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.attackComboStartFraction, .real, 0),
        BehaviorVariableSpec(ActorStateGraphNames.state, .int32, 0)
    ]

    /// Every event the bridge can raise, in `LocomotionGraphNames` order, so an
    /// event id here is that array's index.
    static let events = LocomotionGraphNames.events

    static func eventID(_ name: String) -> Int {
        events.firstIndex(of: name) ?? -1
    }

    /// One static clip per state, named for the state. Keyed through
    /// `BehaviorClipTable.key` because the table normalizes separators and case
    /// on lookup, and a raw key would never be found.
    static var clips: BehaviorClipTable {
        var byName: [String: any BehaviorClip] = [:]
        for state in State.allCases {
            byName[BehaviorClipTable.key(state.name)] = BehaviorStaticClip(
                samples: [BehaviorFixture.sample(bone: 1, x: state.boneX)]
            )
        }
        return BehaviorClipTable(byName: byName)
    }

    // MARK: - Building

    /// Lays the machine out in one table: clips, the wildcard array, the one
    /// local transition array, the eight states, and the machine itself.
    private static func build(into table: inout BehaviorObjectTable) -> HKXPointerTarget {
        var generators: [State: HKXPointerTarget] = [:]
        for state in State.allCases {
            generators[state] = table.add(
                BehaviorFixture.clipGenerator(state.name, animationName: state.name),
                at: 0x100 + state.rawValue * 0x10
            )
        }
        let condition = table.add(
            BehaviorStateMachineFixture.condition(
                "\(LocomotionGraphNames.speed) >= \(Int(runSpeedThreshold))"
            ),
            at: 0x080
        )
        var specs = wildcardSpecs()
        specs.append(BehaviorTransitionSpec(
            eventID(LocomotionGraphNames.moveStart), to: .run, condition: condition
        ))
        let wildcards = table.add(
            BehaviorStateMachineFixture.transitions(specs), at: 0x210
        )
        var states: [HKXPointerTarget?] = []
        for state in State.allCases {
            states.append(table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                    stateId: state.rawValue,
                    name: state.name,
                    generator: generators[state]
                )),
                at: 0x300 + state.rawValue * 0x10
            ))
        }
        return table.add(
            BehaviorStateMachineFixture.machine(
                machineName, states: states, wildcardTransitions: wildcards
            ),
            at: 0x400
        )
    }

    /// The wildcard array: one transition per edge the bridge raises. Jump is
    /// the only pair that does not return to `Idle` — a landing is its own
    /// state, and `moveStop` is what leaves it.
    private static func wildcardSpecs() -> [BehaviorTransitionSpec] {
        [
            (LocomotionGraphNames.moveStart, State.walk),
            (LocomotionGraphNames.moveStop, .idle),
            (LocomotionGraphNames.sprintStart, .sprint),
            (LocomotionGraphNames.sprintStop, .walk),
            (LocomotionGraphNames.sneakStart, .sneak),
            (LocomotionGraphNames.sneakStop, .idle),
            (LocomotionGraphNames.jumpStart, .jump),
            (LocomotionGraphNames.jumpFall, .jump),
            (LocomotionGraphNames.jumpLand, .land),
            (LocomotionGraphNames.swimStart, .swim),
            (LocomotionGraphNames.swimStop, .idle)
        ].map { BehaviorTransitionSpec(eventID($0.0), to: $0.1) }
    }
}

extension BehaviorTransitionSpec {
    /// A wildcard-shaped transition to one of the fixture's states. Conditions
    /// are opt-in: `FLAG_DISABLE_CONDITION` is what the exporter sets on every
    /// transition that carries no condition object, so passing one has to clear
    /// it or the condition would never be read.
    init(
        _ eventId: Int,
        to state: LocomotionAcceptanceFixture.State,
        condition: HKXPointerTarget? = nil
    ) {
        self.init(eventId: eventId, toStateId: state.rawValue)
        self.condition = condition
        flags = condition == nil ? BehaviorTransitionFlag.disableCondition : 0
        // A conditioned transition outranks its unconditioned sibling on the
        // same event, which is how one edge reaches two states.
        priority = condition == nil ? 0 : 1
    }
}
