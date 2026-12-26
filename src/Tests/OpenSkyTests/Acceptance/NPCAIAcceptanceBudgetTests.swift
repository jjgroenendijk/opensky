// AI acceptance, budget half. Movers, perception, and combat ride the shipping
// `animationUpdateBudgetMS`. `NPCMovementRuntime.maximumCPUTimeMilliseconds`
// is a 2 ms slice of that budget, checked to fit inside it. Three fixed-step
// clocks cap what a stalled frame can drive. Timings are synthetic.

import Foundation
@testable import OpenSkyAIPackages
@testable import OpenSkyCombat
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyNavigation
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
@testable import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyRendering
import OpenSkyTagsTesting
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@Suite(.tags(.acceptance))
@MainActor
struct NPCAIAcceptanceBudgetTests {
    // MARK: - Frame budgets

    /// The shipping fly-path update budgets over a frame whose animation time is
    /// the AI scene's: the player's two graphs, the mover's gait clips and the
    /// skinning they feed. The gate passes inside budget and still refuses an
    /// over-budget run, so it is live rather than vacuous.
    @Test
    func aiFramesStayWithinTheShippingUpdateBudgets() throws {
        let inBudget = Self.result(animationMS: [2.6, 3.1, 2.8])
        try validatedFlyUpdateBudgets(render: inBudget, configuration: Self.configuration())
        #expect(inBudget.animationPercentileMS(95) <= 4)

        let overBudget = Self.result(animationMS: [4.5, 6, 5])
        #expect(throws: CellStreamingFlyBenchmarkError.self) {
            try validatedFlyUpdateBudgets(
                render: overBudget, configuration: Self.configuration()
            )
        }
    }

    /// Item 16.4's mover slice is carved out of the same animation budget rather
    /// than added beside it. Stated as a case because "the AI has its own two
    /// milliseconds" is exactly the kind of claim that quietly becomes a second
    /// budget nobody reconciles.
    @Test
    func theMoverSliceFitsInsideTheShippingAnimationBudget() {
        let slice = NPCMovementRuntime.maximumCPUTimeMilliseconds
        #expect(slice > 0)
        #expect(
            slice <= Self.configuration().animationUpdateBudgetMS,
            "the mover slice no longer fits inside the animation budget it is carved from"
        )
    }

    /// The acceptance world has no inventories, so a fighter keeps the weapon it holds.
    @Test
    func aWorldWithoutInventoriesSwapsNoWeapon() throws {
        let chain = try NPCAIAcceptanceChain()
        #expect(chain.combatEquipment(of: .player) == CombatEquipmentFacts())
        #expect(!chain.holdCombatSet(CombatHeldSet(right: FormID(0x500)), on: .player))
        #expect(chain.combatActionEvent("ActionForceEquip", of: .player) == nil)
    }

    // MARK: - Fixed-step bounds

    /// A stalled frame cannot drive an unbounded day. Each of the three
    /// fixed-step clocks the frame runs caps its own contribution, so the worst
    /// case is a fixed number of steps whatever the frame time was.
    @Test
    func aStalledFrameDrivesABoundedNumberOfStepsInEveryClock() throws {
        let chain = try NPCAIAcceptanceChain()
        chain.setHour(9)
        chain.setGuardHostile(true)
        chain.playerFeet = chain.guardFeet + SIMD3(60, 0, 0)
        chain.run(frames: 400) { chain.guardDetection.state == .detected }

        // A full second of stall, many times either fixed step.
        let combatSteps = chain.combat.advance(by: 1)
        let perceptionSteps = chain.perception.advance(by: 1)

        #expect(combatSteps > 0, "the stalled frame stepped no combat at all")
        #expect(combatSteps <= CombatLoopRuntime.maximumStepsPerAdvance)
        #expect(perceptionSteps > 0, "the stalled frame stepped no perception at all")
        #expect(perceptionSteps <= PerceptionRuntime.maximumStepsPerAdvance)
    }

    /// The mover's own bound is a distance rather than a step count: it runs on
    /// the delta it is given, so a stalled frame must not teleport an actor down
    /// its corridor. Measured as travel against what its own gait could cover.
    @Test
    func aStalledFrameDoesNotTeleportAMoverDownItsCorridor() throws {
        let chain = try NPCAIAcceptanceChain()
        #expect(chain.moveGuard(to: NPCAIAcceptanceChain.bedPosition) == .started)
        chain.run(frames: 20)
        let before = chain.guardFeet

        chain.frame(dt: 1)

        let travelled = simd_distance(chain.guardFeet, before)
        let ceiling = PlayerMovementConfiguration.synthetic.runSpeed.value
        #expect(travelled >= 0)
        #expect(
            travelled <= ceiling,
            "a stalled frame moved the guard \(travelled) units, over its own run speed"
        )
    }

    /// The other end of the same rule: a frame worth zero time advances no
    /// mover, no detection check and no fight.
    @Test
    func apausedFrameDrivesNothingAtAll() throws {
        let chain = try NPCAIAcceptanceChain()
        chain.setHour(9)
        chain.setGuardHostile(true)
        chain.playerFeet = chain.guardFeet + SIMD3(60, 0, 0)
        #expect(chain.moveGuard(to: NPCAIAcceptanceChain.bedPosition) == .started)
        chain.run(frames: 40)

        let feet = chain.guardFeet
        let detection = chain.guardDetection
        let phase = chain.combat.phase(of: NPCAIAcceptanceChain.guardKey)
        for _ in 0 ..< 30 {
            chain.frame(dt: 0)
        }

        #expect(chain.guardFeet == feet)
        #expect(chain.guardDetection == detection)
        #expect(chain.combat.phase(of: NPCAIAcceptanceChain.guardKey) == phase)
    }

    // MARK: - Fixtures

    /// A benchmark result whose only interesting axis is animation time; the
    /// other three sit comfortably inside their budgets so a failure names the
    /// axis this suite is about.
    private static func result(animationMS: [Double]) -> OffscreenBenchResult {
        OffscreenBenchResult(
            frameMS: [8, 9, 8],
            windowSummaries: [],
            animationMS: animationMS,
            shadowMS: [0.4, 0.5, 0.4],
            audioUpdateMS: [0.1, 0.1, 0.1],
            scriptUpdateMS: [0.2, 0.3, 0.2]
        )
    }

    /// The shipping fly-path budgets, matching the defaults of
    /// `FlyPathGateRealDataTests`, spelled the way `LocomotionAcceptanceBudgetTests` and
    /// `CombatAcceptanceBudgetTests` spell them because they are private to that
    /// test.
    private static func configuration() -> CellStreamingFlyBenchmarkConfiguration {
        CellStreamingFlyBenchmarkConfiguration(
            start: CellCoordinate(x: 0, y: 0),
            size: (width: 1, height: 1),
            maxFrames: 1,
            footprintCapMB: 1024,
            collisionBuildBudgetMS: 750,
            actorBuildBudgetMS: 3000,
            animationUpdateBudgetMS: 4,
            shadowUpdateBudgetMS: 1.5,
            audioUpdateBudgetMS: 0.5,
            scriptUpdateBudgetMS: 0.5
        )
    }
}
