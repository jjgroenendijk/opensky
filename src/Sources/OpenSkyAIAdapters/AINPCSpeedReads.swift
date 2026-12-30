// The speeds an NPC moves at this step: its movement type, then its speed multiplier, worn
// armour, drawn weapon, and race rates. See docs/skyrim/ai/navigation.md#npc-path-following.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// Reads one NPC's movement speed inputs from the session.
struct AINPCSpeedReads {
    let hosts: any AIWorldHosts
    let settings: MovementSpeedSettings

    func speeds(of actor: ReferenceKey) -> ActorMovementSpeeds {
        var result = ActorMovementSpeeds(
            speeds: AIRecordReads(game: hosts).movementSpeeds(of: actor)
        )
        let holder = hosts.actorWorld.actorValueHolder(for: actor)
        let speedMult = holder.flatMap { holder in
            hosts.actorValues.runtime?.value(at: ActorValueIndex.speedMult, on: holder)
        }
        result.multiplier = speedMult.map(ActorMovementSpeeds.multiplier(speedMult:)) ?? 1
        if let holder {
            let waterWalking = ActorValueIdentity.index(named: "Water Walking").flatMap {
                hosts.actorValues.runtime?.value(at: $0, on: holder)
            }
            result.walksOnWater = (waterWalking ?? 0) != 0
            result.holdsSwimDepth = hosts.magicWorld.actorHasKeyword(
                ActorTypeKeyword.horse, on: holder
            )
        }
        let fighting = (hosts.combat.loop?.activity(of: actor) ?? .notFighting) != .notFighting
        result.isFighting = fighting
        let worn = hosts.streamer.inventoryHolder(of: actor)
            .map { hosts.inventory.armourWeights.wornArmourWeight(of: $0) } ?? 0
        result.runShare = settings.encumbranceFactor(weight: worn, weaponDrawn: fighting)
        let race = hosts.effectsWorld.race(of: actor)
        result.tiltsFrontBack = hosts.streamer.actors.characterPitch(of: actor)
            ?? (race?.flags.contains(.tiltsFrontBack) == true)
        result.tiltsLeftRight = race?.flags.contains(.tiltsLeftRight) == true
        if let properties = race?.details.properties {
            let ramp = MovementRamp(
                accelerationTime: properties.accelerationRate,
                decelerationTime: properties.decelerationRate,
                angularAccelerationTime: properties.angularAccelerationRate
            )
            let isDodging = hosts.combat.loop?.isDodging(actor) == true
            func inCombat(deceleration: Float) -> MovementRamp {
                ramp.inCombat(
                    acceleration: isDodging
                        ? settings.dodgeAccelerationMult : settings.combatAccelerationMult,
                    deceleration: isDodging ? settings.dodgeDecelerationMult : deceleration,
                    rotation: settings.combatRotationMult
                )
            }
            result.ramp = fighting ? inCombat(deceleration: settings.combatDecelerationMult) : ramp
            result.brakingRamp = fighting
                ? inCombat(deceleration: settings.combatSlowdownDecelerationMult) : nil
        }
        return result
    }
}
