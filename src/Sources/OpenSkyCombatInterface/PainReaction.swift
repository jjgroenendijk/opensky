// The pain reaction: the player's screen flashes with the `GetHit` image-space modifier and
// the controller's right motor rumbles; an NPC says a Hit line instead. Each actor reacts
// at most once per `fPainDelay`. See docs/skyrim/combat/hit-reactions.md#pain-reaction.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// What hurt the actor.
nonisolated public enum PainCause: String, Equatable, Sendable, CaseIterable {
    case drowning
    case damagingWater
    case hardLanding
    /// A hostile effect that is not painless started, from a spell that is not an ability.
    case hostileEffect

    /// Drowning makes no sound; every other cause makes an NPC say a Hit line.
    public var speaksHitLine: Bool {
        self != .drowning
    }
}

nonisolated public struct PainSettings: Equatable, Sendable {
    /// `fPainDelay`: the shortest time between two reactions of one actor.
    public var delaySeconds: Float = 1.5
    /// `fGetHitPainMult`: the strength of the `GetHit` image-space modifier.
    public var flashStrength: Float = 1.5
    /// `fRumblePainStrength` and `fRumblePainTime`: the right motor's buzz.
    public var rumbleStrength: Float = 0.75
    public var rumbleSeconds: Float = 0.5
    /// `fImpactShaderMaxDistance`: how far from the player a `HitShader` text key still
    /// starts `GetHit`.
    public var hitShaderMaxDistance: Float = 5000

    public static let vanilla = Self()

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = vanilla
        store.read("fPainDelay", into: &settings, \.delaySeconds)
        store.read("fGetHitPainMult", into: &settings, \.flashStrength)
        store.read("fRumblePainStrength", into: &settings, \.rumbleStrength)
        store.read("fRumblePainTime", into: &settings, \.rumbleSeconds)
        store.read("fImpactShaderMaxDistance", into: &settings, \.hitShaderMaxDistance)
        return settings
    }
}

/// A "HitShader" text key in a model's controller sequence starts `GetHit` on the
/// reference that plays it (docs/skyrim/rendering/image-space.md#blur-effects).
nonisolated public enum HitShaderKey {
    /// The key matches on its first 15 characters, in any case.
    public static func matches(_ textKey: String) -> Bool {
        textKey.count >= marker.count
            && textKey.prefix(marker.count).lowercased() == marker
    }

    private static let marker = "enum: hitshader"

    /// 0.1 at the maximum distance up to 5 at the player; nil past the maximum.
    public static func strength(distance: Float, settings: PainSettings) -> Float? {
        let reach = settings.hitShaderMaxDistance
        guard distance.isFinite, reach > 0, distance <= reach else { return nil }
        return 0.1 + 4.9 * (1 - max(distance, 0) / reach)
    }
}

/// One pain reaction that passed its delay.
nonisolated public struct PainReaction: Equatable, Sendable {
    public let actor: ReferenceKey
    public let cause: PainCause
    public let settings: PainSettings

    public init(actor: ReferenceKey, cause: PainCause, settings: PainSettings) {
        self.actor = actor
        self.cause = cause
        self.settings = settings
    }

    /// The `GetHit` image-space modifier, `Skyrim.esm` 0x162.
    public static let getHitModifier = FormID(0x162)
}

/// The time left before each actor may react to pain again.
nonisolated public struct PainWaits: Equatable, Sendable {
    public private(set) var seconds: [ReferenceKey: Float] = [:]

    public init() {}

    /// True, and the wait starts, when `actor` may react now.
    public mutating func react(_ actor: ReferenceKey, delay: Float) -> Bool {
        guard seconds[actor] == nil else { return false }
        if delay > 0 {
            seconds[actor] = delay
        }
        return true
    }

    public mutating func advance(by delta: Float) {
        seconds = seconds.compactMapValues { $0 > delta ? $0 - delta : nil }
    }
}
