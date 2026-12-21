// `PlayIdle` refuses an actor that is not loaded, gets in or out of furniture, is dead or
// knocked down, or whose race does not use the idle's tree; a graph that takes no event
// makes it false too, and a queued idle is true.

@testable import OpenSkyActorPresentation
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct ScriptedIdleRulesTests {
    private static let character = "actors\\character\\"

    @Test func eachRefusalCase() {
        let loaded = ScriptedIdleActor(isLoaded: true, projectFolder: Self.character)
        #expect(ScriptedIdleRules.refusal(loaded, idleFolder: Self.character) == nil)
        #expect(ScriptedIdleRules.refusal(
            ScriptedIdleActor(isLoaded: false), idleFolder: nil
        ) == .noProcess)
        for state in [FurnitureUse.SitState.loading, .readyToSit, .readyToStand] {
            var sitting = loaded
            sitting.sitState = state
            #expect(ScriptedIdleRules.refusal(sitting, idleFolder: Self.character) == .sitting)
        }
        var seated = loaded
        seated.sitState = .sitting
        #expect(ScriptedIdleRules.refusal(seated, idleFolder: Self.character) == nil)
        var dead = loaded
        dead.isDead = true
        #expect(ScriptedIdleRules.refusal(dead, idleFolder: nil) == .deadOrKnockedDown)
        var down = loaded
        down.isKnockedDown = true
        #expect(ScriptedIdleRules.refusal(down, idleFolder: nil) == .deadOrKnockedDown)
        #expect(ScriptedIdleRules.refusal(
            loaded, idleFolder: "actors\\dragon\\"
        ) == .otherTree)
    }

    @Test func theResultFollowsTheGraph() {
        let played = IdleReport(
            actor: .player, source: "fired", trace: [], chosen: "IdleX", plan: nil, seconds: 2,
            failure: nil
        )
        #expect(ScriptedIdleRules.result(played, tookEvent: true) == nil)
        #expect(ScriptedIdleRules.result(played, tookEvent: false) == .graphRefused)
        let queued = IdleReport(
            actor: .player, source: "fired", trace: [], chosen: "IdleX", plan: nil, seconds: 0,
            failure: "loading"
        )
        #expect(ScriptedIdleRules.result(queued, tookEvent: false) == nil)
        let failed = IdleReport(
            actor: .player, source: "fired", trace: [], chosen: nil, plan: nil, seconds: 0,
            failure: "no idle passed its conditions"
        )
        #expect(ScriptedIdleRules.result(failed, tookEvent: false) == .conditions)
        #expect(ScriptedIdleRules.result(nil, tookEvent: false) == .conditions)
    }
}

/// A paired clip's root turns about X and Y become tilt pitch and roll.
struct PairedTiltTurnTests {
    @Test func aRootTurnAboutXIsPitchAndAboutYIsRoll() {
        let pitch = ActorGraphRootMotion.tiltTurn(of: simd_quatf(angle: 0.1, axis: SIMD3(1, 0, 0)))
        #expect(abs(pitch.x - 0.1) < 0.0001 && abs(pitch.y) < 0.0001)
        let roll = ActorGraphRootMotion.tiltTurn(of: simd_quatf(angle: -0.2, axis: SIMD3(0, 1, 0)))
        #expect(abs(roll.y + 0.2) < 0.0001 && abs(roll.x) < 0.0001)
    }
}
