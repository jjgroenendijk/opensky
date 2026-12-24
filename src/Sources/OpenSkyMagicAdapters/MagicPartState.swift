// What the Magic adapter parts remember between calls. The owner keeps one and hands it to
// each part that needs it, so no part holds the owner.

import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyMagicInterface

public final class MagicPartState {
    /// The NPCs a Grab Actor effect holds through the ridden-actor hold.
    public var grabbedActors: Set<ReferenceKey> = []
    /// The `MGEF` casting light each readying caster shows, by caster.
    var castingLights: [CastingLightSlot: ReferenceKey] = [:]
    /// How many beams each concentrating hand has launched (docs/skyrim/magic/lightning-beams.md).
    var beamLaunches: [CastingLightSlot: Int] = [:]
    /// How many launches of each concentrating hand detection has heard.
    var heardLaunches: [CastingLightSlot: Int] = [:]
    /// Seconds until each concentrating hand launches its flame again.
    var flameTimers: [CastingLightSlot: Float] = [:]
    /// Turns the ring of rays each flame launch casts.
    var flameRandom = ConditionRandom()
    /// Race and base keywords never change in a session, and a lookup decodes the record.
    public var actorKeywordAnswers: [ActorKeywordQuery: Bool] = [:]

    init() {}
}

/// One hand of one caster that holds a casting light.
nonisolated struct CastingLightSlot: Hashable, Sendable {
    let caster: ReferenceKey
    let hand: SpellHand
}
