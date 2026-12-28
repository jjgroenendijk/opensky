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
    /// The flame of each held spell and each breath.
    var flames: [FlameSlot: HeldFlameState] = [:]
    private var flameCount = 0
    /// Turns the ring of rays each flame launch casts.
    var flameRandom = ConditionRandom()
    /// Race and base keywords never change in a session, and a lookup decodes the record.
    public var actorKeywordAnswers: [ActorKeywordQuery: Bool] = [:]

    init() {}

    /// The flame that lives in `slot`, or a new one.
    func flame(in slot: FlameSlot) -> HeldFlameState {
        if let known = flames[slot] {
            return known
        }
        flameCount += 1
        return HeldFlameState(number: flameCount)
    }
}

/// Who casts a flame and from which hand; no hand is the voice, or a script's cast.
nonisolated struct FlameSlot: Hashable, Sendable {
    let caster: ReferenceKey
    let hand: SpellHand?
    var isScripted = false
}

nonisolated struct HeldFlameState: Sendable {
    let number: Int
    /// Seconds until the next launch; nil before the first.
    var timer: Float?
    var lengthShare: Float = 1
}

/// One hand of one caster that holds a casting light, or the cast a script gave it.
nonisolated struct CastingLightSlot: Hashable, Sendable {
    let caster: ReferenceKey
    let hand: SpellHand
    var isScripted = false
}
