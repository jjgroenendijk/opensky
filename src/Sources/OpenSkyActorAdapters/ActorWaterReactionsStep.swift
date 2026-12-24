// Every actor's breath under water, the NPC swim-up for air, and the leave-water gasp
// (docs/skyrim/world/walk-mode.md#other-water-reactions). The player's own breath and drowning stay
// in `PlayerBreath`; this step only times the player's gasp.

import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkySessionInterface
import simd

/// The numbers one frame of the water step shares across actors.
struct ActorWaterFrame {
    var delta: Float
    var breathSeconds: Float
    /// The swim speed of a race without a swim movement type, before scale and `SpeedMult`.
    var swimSpeed: Float
    /// The player's head is under water.
    var playerUnderWater: Bool
}

/// Advances `ActorWaterBreath` for each wet actor and acts on its reactions.
struct ActorWaterReactionsStep {
    /// The leave-water-breath topic subtype.
    static let gaspTopic: FourCC = "LWBS"

    let game: any ActorBreathHost & ActorWorldHost

    func advance(
        _ frame: ActorWaterFrame,
        actors: [CombatActorObservation],
        states: inout [ReferenceKey: ActorWaterBreath],
        holder: (ReferenceKey) -> ActorValueHolder?
    ) {
        guard frame.delta > 0 else { return }
        var seen = Set<ReferenceKey>()
        let player = Input(
            key: .player, isUnderWater: frame.playerUnderWater, keepsBreath: true, depth: 0,
            swimSpeed: 0, mayStartSurfacing: false
        )
        advance(player, frame: frame, states: &states)
        seen.insert(.player)
        for actor in actors where !actor.isDead && actor.key != .player {
            seen.insert(actor.key)
            guard let input = input(of: actor, frame: frame, holder: holder) else {
                states[actor.key] = nil
                continue
            }
            if !input.isUnderWater, states[actor.key] == nil { continue }
            guard hasAIProcess(actor.key) else {
                states[actor.key] = nil
                continue
            }
            advance(input, frame: frame, states: &states)
        }
        for key in states.keys where !seen.contains(key) {
            states[key] = nil
        }
    }

    /// An actor the package runtime drives has an AI process.
    private func hasAIProcess(_ actor: ReferenceKey) -> Bool {
        game.packages.readout(for: actor) != nil
    }

    /// The forward walk speed of the race's swim movement type, walking or running.
    private func swimSpeed(of race: Race?, frame: ActorWaterFrame) -> Float {
        let types = game.actorRecords?.movementTypes
        let type = race?.details.baseMovementType("SWMV").flatMap { types?.type(formID: $0) }
        return type.flatMap { ActorMovementSpeeds.speeds(of: $0, race: race?.details) }?
            .forwardWalk ?? frame.swimSpeed
    }

    struct Input {
        var key: ReferenceKey
        var isUnderWater: Bool
        var keepsBreath: Bool
        var depth: Float
        var swimSpeed: Float
        var mayStartSurfacing: Bool
        var surfacePoint = SIMD3<Float>.zero
    }

    private func input(
        of actor: CombatActorObservation, frame: ActorWaterFrame,
        holder: (ReferenceKey) -> ActorValueHolder?
    ) -> Input? {
        let water = game.streamer.collision.water(at: actor.feet)
        let height = actor.capsule.height * actor.scale
        let under = PlayerBreath.isSubmerged(
            feetZ: actor.feet.z, bodyHeight: height, waterSurface: water?.surface
        )
        let race = game.effectsWorld.race(of: actor.key)
        let flags = race?.flags ?? []
        let onlySwims = flags.contains(.swims) && !flags.contains(.walks)
            && !flags.contains(.flies)
        let actorHolder = holder(actor.key)
        let runtime = game.actorValues.runtime
        let value = { (name: String) -> Float? in
            ActorValueIdentity.index(named: name).flatMap { index in
                actorHolder.flatMap { runtime?.value(at: index, on: $0) }
            }
        }
        if (value("Water Walking") ?? 0) > 0 { return nil }
        let speedMult = abs(value("SpeedMult") ?? 100)
        let surface = water?.surface ?? actor.feet.z
        return Input(
            key: actor.key, isUnderWater: under,
            keepsBreath: onlySwims || (value("Water Breathing") ?? 0) > 0,
            depth: surface - actor.feet.z,
            swimSpeed: swimSpeed(of: race, frame: frame) * actor.scale
                * (speedMult == 0 ? 1 : speedMult / 100),
            mayStartSurfacing: !onlySwims,
            surfacePoint: SIMD3(actor.feet.x, actor.feet.y, surface + ActorWaterBreath.surfaceLift)
        )
    }

    private func advance(
        _ input: Input, frame: ActorWaterFrame, states: inout [ReferenceKey: ActorWaterBreath]
    ) {
        var state = states[input.key] ?? ActorWaterBreath(fullSeconds: frame.breathSeconds)
        let reaction = state.advance(ActorWaterStep(
            isUnderWater: input.isUnderWater, keepsBreath: input.keepsBreath, depth: input.depth,
            swimSpeed: input.swimSpeed, mayStartSurfacing: input.mayStartSurfacing,
            seconds: frame.delta
        ))
        let wet = input.isUnderWater || state.isSurfacing || state.underWaterSeconds > 0
        states[input.key] = wet || input.key == .player ? state : nil
        if state.isSurfacing, reaction.startsSurfacing || !game.streamer.isActorWalking(input.key) {
            game.streamer.actors.moveActor(input.key, to: input.surfacePoint, gait: .swim)
        }
        if reaction.gasps, !game.audio.isSpeaking(input.key) {
            let target: ReferenceKey? = input.key == .player ? nil : .player
            game.storyWorld.sayTopic(Self.gaspTopic, speaker: input.key, lookAt: target)
        }
    }
}
