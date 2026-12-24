// The presentation links a landed spell names through its MGEF records: the
// image-space modifier, the hit shader, the hit effect art, and the explosion.
// The magic coordinator reports them; the effects adapter acts on them.
// See docs/opensky/rendering/visual-effects.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One MGEF's presentation links, still raw and written in `plugin`.
nonisolated public struct SpellHitEffectLinks: Equatable, Sendable {
    /// The plugin the links below are written in: the MGEF's own.
    public let plugin: String
    public let imageSpaceModifier: FormID?
    public let hitShader: FormID?
    public let hitEffectArt: FormID?
    /// The plugin a `DUAL` or `RFCT` hit link is written in; nil means `plugin`.
    public var hitShaderPlugin: String?
    public var hitEffectArtPlugin: String?
    public let explosion: FormID?
    /// The MGEF's On Hit sound, a load-order `SNDR`: it "plays when this effect is
    /// applied to its target" (CK wiki "Magic Effect").
    public var hitSound: FormID?
    /// The spell entry's area, feet. A non-zero area sets off the explosion.
    public let area: UInt32
    /// The spell entry's duration, seconds. Zero means the hit is instant.
    public let duration: UInt32
    /// An Absorb effect, whose instant hit visual lasts `fMagicAbsorbVisualTimer`.
    public var isAbsorb = false
    /// The spell's main effect, the only one whose explosion goes off.
    public var isMain = false
    /// The `MGEF` has the Hostile flag; without it the explosion does no damage.
    public var isHostile = false
    /// `MGEF` Gory Visuals: with gore off, the hit shader and art do not start.
    public var isGory = false
    /// The effect's `RFCT` has flag 0x1: its hit art turns to face the caster.
    public var artFacesCaster = false
    /// `MGEF` Effects Persist: the hit shader and art last until the active effect ends, the
    /// sound for `duration`. Without it they play once (docs/skyrim/formats/magic-records.md).
    public var persists = false
    /// The MGEF itself, whose active effect a persisting look follows.
    public var magicEffect: ReferenceKey?

    /// How long the sound lasts, and the look of an effect no active effect stands for. Nil
    /// when they play once.
    public var lastingSeconds: Float? {
        persists && duration > 0 ? Float(duration) : nil
    }

    public init(
        plugin: String,
        imageSpaceModifier: FormID? = nil,
        hitShader: FormID? = nil,
        hitEffectArt: FormID? = nil,
        explosion: FormID? = nil,
        area: UInt32 = 0,
        duration: UInt32 = 0
    ) {
        self.plugin = plugin
        self.imageSpaceModifier = imageSpaceModifier
        self.hitShader = hitShader
        self.hitEffectArt = hitEffectArt
        self.explosion = explosion
        self.area = area
        self.duration = duration
    }
}

nonisolated extension SpellHitEffectLinks {
    /// The place of the hit effect art in `hitEffects`.
    public static let artSlot = 1

    /// The hit shader and the hit effect art, each with the plugin its link is written in.
    public var hitEffects: [(link: FormID?, plugin: String)] {
        [(hitShader, hitShaderPlugin ?? plugin), (hitEffectArt, hitEffectArtPlugin ?? plugin)]
    }
}

/// One landed spell, after its effects were applied.
nonisolated public struct SpellHitEvent: Equatable, Sendable {
    public let hit: SpellHit
    public let links: [SpellHitEffectLinks]

    public init(hit: SpellHit, links: [SpellHitEffectLinks]) {
        self.hit = hit
        self.links = links
    }
}

nonisolated extension MagicEffectStore {
    /// `SNDD` kind 5, On Hit (UESP "Skyrim Mod:Mod File Format/MGEF").
    static let onHitSoundKind: UInt32 = 5

    /// The links of every entry in `payload` whose MGEF resolves, the main one marked.
    public func hitEffectLinks(of payload: SpellPayload) -> [SpellHitEffectLinks] {
        let effects = resolvedEffects(
            payload.entries, fromPlugin: payload.sourcePlugin, castingType: .fireAndForget
        )
        let main = MainMagicEffect.index(of: effects, concentration: false)
        return payload.entries.enumerated().compactMap { index, entry -> SpellHitEffectLinks? in
            guard
                let resolved = resolve(entry, fromPlugin: payload.sourcePlugin),
                let effect = resolved.effect.data
            else { return nil }
            let shows = !effect.flags.contains(.noHitEffect)
            let dual = payload.isDualCast
            let shader = shows
                ? Self.hitLink(
                    of: resolved,
                    dualCast: dual,
                    (\.effectShader, \.shader),
                    own: effect.hitShader
                )
                : nil
            let art = shows
                ? Self.hitLink(
                    of: resolved,
                    dualCast: dual,
                    (\.hitEffectArt, \.effectArt),
                    own: effect.hitEffectArt
                )
                : nil
            var links = SpellHitEffectLinks(
                plugin: resolved.sourcePlugin,
                imageSpaceModifier: effect.imageSpaceModifier,
                hitShader: shader?.link,
                hitEffectArt: art?.link,
                explosion: effect.explosion,
                area: entry.area,
                duration: entry.duration
            )
            links.hitShaderPlugin = shader?.plugin
            links.hitEffectArtPlugin = art?.plugin
            links.isAbsorb = effect.archetype == .absorb
            links.isMain = index == main
            links.isHostile = effect.flags.contains(.hostile)
            links.isGory = effect.flags.contains(.goryVisuals)
            links.persists = effect.flags.contains(.effectsPersist)
            links.magicEffect = resolved.key
            links.artFacesCaster = resolved.hitVisuals?.facesTarget == true
            links.hitSound = resolved.effect.sounds.first { $0.kind == Self.onHitSoundKind }
                .flatMap(\.descriptor)
                .flatMap { resolvedID($0, fromPlugin: resolved.sourcePlugin) }
                .flatMap(loadOrderFormID)
            return links
        }
    }

    /// One hit link: a dual cast's `DUAL` link first. Else an `RFCT`, when the effect has one,
    /// decides alone, even with the field empty; only without it the effect's own link counts.
    /// See docs/skyrim/formats/art-objects.md.
    private static func hitLink(
        of resolved: ResolvedMagicEffect,
        dualCast: Bool,
        _ link: (dual: KeyPath<DualCastData.Art, FormID?>, visuals: KeyPath<VisualEffect, FormID?>),
        own: FormID?
    ) -> (link: FormID, plugin: String?)? {
        if dualCast, let link = resolved.dualCastArt?[keyPath: link.dual] {
            return (link, resolved.dualCastPlugin)
        }
        if let visuals = resolved.hitVisuals {
            return visuals[keyPath: link.visuals].map { ($0, resolved.hitVisualsPlugin) }
        }
        return own.map { ($0, nil) }
    }
}
