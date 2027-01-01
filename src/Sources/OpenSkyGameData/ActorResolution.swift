// Actor template-chain resolution: follow NPC_ TPLT links through NPC_ and LVLN
// targets, then resolve each field group to the chain record that provides it,
// driven by the ACBS template flags. A field delegates upward only while its
// flag is set. See docs/skyrim/actors/actor-resolution.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// Terminal resolution failures. Per-field fallbacks never throw; only a
/// broken chain (dangling FormID, cycle, unusable list) does.
nonisolated public enum ActorResolveError: Error, Equatable {
    /// Base or template FormID matches no NPC_ / LVLN record.
    case missingTarget(FormID, referencedBy: FormID?)
    /// TPLT/LVLN graph revisited a record; chain in visit order.
    case cycle([FormID])
    /// Leveled list with no entries — nothing to place.
    case emptyLeveledList(FormID, referencedBy: FormID?)
}

/// One hop in a resolved template chain, base first.
nonisolated public enum ActorChainLink: Equatable, Sendable {
    case npc(FormID)
    /// A leveled list hop plus the entry the roll chose.
    case leveled(list: FormID, chosen: FormID)
}

/// An appearance field paired with the NPC_ record that provided it.
nonisolated public struct ActorSourcedField<Value: Equatable>: Equatable {
    public let value: Value
    public let source: FormID
}

nonisolated extension ActorSourcedField: Sendable where Value: Sendable {}

/// Appearance-relevant fields of one actor after template resolution.
nonisolated public struct ResolvedActorAppearance: Equatable, Sendable {
    public let base: FormID
    public let chain: [ActorChainLink]
    public let isFemale: ActorSourcedField<Bool>
    public let race: ActorSourcedField<FormID?>
    /// VTCK, inherited through `useTraits` with the other Traits-tab fields.
    public let voiceType: ActorSourcedField<FormID?>
    public let wornArmor: ActorSourcedField<FormID?>
    public let headParts: ActorSourcedField<[FormID]>
    /// HCLF, a CLFM. A Traits-tab field, like the head parts it tints.
    public let hairColor: ActorSourcedField<FormID?>
    public let defaultOutfit: ActorSourcedField<FormID?>
    /// NAM7, 0 (thin) to 100 (heavy), a Traits-tab field. A record without it
    /// reads as 50, which is an assumption: no source gives the default.
    public var weight: Float = defaultWeight
    public static let defaultWeight: Float = 50
    /// SOFT, an OTFT, inherited with the inventory. Its items are carried, not worn.
    public var sleepOutfit: FormID?
    /// NAM6, the height as a share of the race's height. A Traits-tab field.
    public var height: Float = 1
    /// OBND of the base record itself, never of a template.
    public var bounds: ObjectBounds?
    /// QNAM, the skin colour of the body's skin-tint shapes. A Traits-tab field.
    public var skinTone: SIMD3<Float>?
    /// FTST, the face texture set (complexion). A Traits-tab field; nil uses the race's.
    public var faceTexture: FormID?
    /// NAM9 sliders, NAMA parts, and the TINI tint layers: the face an assembled head
    /// shows. Traits-tab fields.
    public var faceMorphs: [Float] = []
    public var faceParts: [Int32] = []
    public var tintLayers: [ActorTintLayer] = []
    /// ACBS 0x80000, a Traits-tab flag: the graph of the opposite sex runs.
    public var usesOppositeSexAnimations = false
}

/// Stat-relevant fields of one actor after template resolution. Separate from
/// `ResolvedActorAppearance`: stats follow `useStats` and feed
/// `ActorValueDerivation`. The race is resolved here too, for the starting
/// attributes.
nonisolated public struct ResolvedActorStats: Equatable {
    /// RNAM, resolved through `useTraits` — the Creation Kit puts race on the
    /// Traits tab, not the Stats tab.
    public let race: ActorSourcedField<FormID?>
    /// RNAM of the record that supplies the stats: the race the starting attributes
    /// come from. This differs from `race`, and no source documents it; probing
    /// `Skyrim.esm` against baked DNAM values settles it (`ActorValueRealDataTests`).
    /// Only `ActorValueDerivation` reads this; the renderer uses `race`.
    public let statsRace: ActorSourcedField<FormID?>
    /// ACBS stat words plus CNAM, resolved through `useStats`: "Use stats
    /// (Stats tab, including level, autocalc, skills, health/magicka/stamina,
    /// speed, bleedout, class)" (UESP NPC_ ACBS template data flags).
    public let stats: ActorSourcedField<ActorBase.Stats>
    /// The ACBS auto-calc and PC-level-mult bits, which sit on the Stats tab
    /// and therefore ride `useStats` with the words beside them.
    public let autoCalculatesStats: ActorSourcedField<Bool>
    public let usesPlayerLevelMultiplier: ActorSourcedField<Bool>
    /// The ACBS bleedout override in health points, nil when its flag is clear.
    public var bleedoutOverride: ActorSourcedField<Int16?>?
}

/// Ordered AI package stack after `useAIPackages` template inheritance.
nonisolated public struct ResolvedActorPackages: Equatable {
    public let packages: ActorSourcedField<[FormID]>
    /// The FLST package lists: `DPLT` and the four overrides, which ride `useDefPackList`.
    public let lists: ActorSourcedField<ActorPackageListIDs>
}

/// The default list and the four override lists of the AI Packages tab
/// (<https://ck.uesp.net/wiki/AI_Packages_Tab>), each a FLST of packages.
nonisolated public struct ActorPackageListIDs: Equatable, Sendable {
    public var defaults: FormID?
    public var spectator: FormID?
    public var observeDeadBody: FormID?
    public var guardWarn: FormID?
    public var combat: FormID?

    public init(
        defaults: FormID? = nil, spectator: FormID? = nil, observeDeadBody: FormID? = nil,
        guardWarn: FormID? = nil, combat: FormID? = nil
    ) {
        self.defaults = defaults
        self.spectator = spectator
        self.observeDeadBody = observeDeadBody
        self.guardWarn = guardWarn
        self.combat = combat
    }
}

/// Authored spell list after `useSpellList` template inheritance. Its own struct,
/// because it follows its own ACBS bit and feeds the spellbook.
nonisolated public struct ResolvedActorSpells: Equatable {
    /// SPLO, resolved through `useSpellList`.
    public let spells: ActorSourcedField<[FormID]>
    /// PRKR, resolved through the same flag: UESP names it "Use spelllist (both
    /// spells and perks)".
    public let perks: ActorSourcedField<[FormID]>
    /// RNAM, resolved through `useTraits` — the race whose own `SPLO` run every
    /// member of it carries.
    public let race: ActorSourcedField<FormID?>
}

/// Faction memberships and AI attributes after template inheritance. SNAM follows
/// its own ACBS bit. AIDT rides along on its own flag, because hostility reads
/// memberships and aggression together.
nonisolated public struct ResolvedActorFactions: Equatable {
    /// SNAM, resolved through `useFactions`.
    public let factions: ActorSourcedField<[ActorBase.FactionMembership]>
    /// AIDT, resolved through `useAIData` — the flag UESP names "Use AI Data
    /// (AI Data tab, including aggression, confidence, morality, combat style
    /// and gift filter)". Nil when the providing record authors none.
    public let aiData: ActorSourcedField<ActorAIData?>
    /// CRIF, resolved through `useFactions` beside SNAM: the Creation Kit shows the
    /// crime faction on the Factions tab.
    public var crimeFaction: FormID? {
        crimeFactionField.value
    }

    public let crimeFactionField: ActorSourcedField<FormID?>
    /// The placed base has the Unique flag and no leveled list picked it.
    public var isUnique = false
}

/// Resolves template chains against pre-built single-plugin record indexes
/// (raw-FormID keys, matching CellSceneBuilder's convention).
nonisolated public struct ActorTemplateResolver: Sendable {
    public let actors: [UInt32: ActorBase]
    public let leveledActors: [UInt32: LeveledList]
    /// LVSP decodes by raw FormID. An actor's `SPLO` run can name leveled spell lists,
    /// so the spell baseline must expand them. Defaulted, so older fixtures still
    /// build.
    public let leveledSpells: [UInt32: LeveledList]
    public let skippedRecords: SkippedRecords
    /// The roll an `LVLN` hop and every list an actor carries go through.
    public var leveling: LeveledListRoller
    /// The placed reference's roll. Nil rolls for the base itself.
    public private(set) var placedRoll: LeveledRoll?

    public init(
        actors: [UInt32: ActorBase],
        leveledActors: [UInt32: LeveledList],
        leveledSpells: [UInt32: LeveledList] = [:],
        skippedRecords: SkippedRecords = SkippedRecords(),
        leveling: LeveledListRoller = LeveledListRoller()
    ) {
        self.actors = actors
        self.leveledActors = leveledActors
        self.leveledSpells = leveledSpells
        self.skippedRecords = skippedRecords
        self.leveling = leveling
    }

    /// This resolver for one placed reference, so every field resolves through its roll.
    public func rolling(_ roll: LeveledRoll?) -> Self {
        var copy = self
        copy.placedRoll = roll
        return copy
    }

    /// The roll the walk from `base` takes.
    public func roll(for base: FormID) -> LeveledRoll {
        placedRoll ?? leveling.roll(forActor: base)
    }

    static func build(from file: ESMFile, localized _: Bool) -> ActorTemplateResolver {
        build(from: LoadOrderPlugins(file: file))
    }

    /// Indexes every plugin's decodable NPC_, LVLN, and LVSP records; a later
    /// override wins. Undecodable records resolve as missing targets.
    public static func build(
        from loadOrder: LoadOrderPlugins,
        leveling: LeveledListRoller = LeveledListRoller()
    ) -> ActorTemplateResolver {
        var skipped = SkippedRecords()
        return ActorTemplateResolver(
            actors: loadOrder.indexRecordsInParallel(of: "NPC_", skipped: &skipped) {
                try ActorBase(record: $0, localized: $1)
            },
            leveledActors: loadOrder.indexRecordsInParallel(of: "LVLN", skipped: &skipped) {
                try LeveledList(record: $0)
            },
            leveledSpells: loadOrder.indexRecordsInParallel(of: "LVSP", skipped: &skipped) {
                try LeveledList(record: $0)
            },
            skippedRecords: skipped,
            leveling: leveling
        )
    }

    /// The race a script gave the actor, else the one of its records.
    private func race(
        in npcs: [ActorBase], flag: ActorBase.TemplateFlags
    ) -> ActorSourcedField<FormID?> {
        let own = resolveField(in: npcs, flag: flag) {
            ActorSourcedField(value: $0.race, source: $0.formID)
        }
        return placedRoll?.race.map { ActorSourcedField(value: $0, source: own.source) } ?? own
    }

    public func resolve(base: FormID) throws -> ResolvedActorAppearance {
        let (npcs, chain) = try resolveChain(base: base)
        var appearance = ResolvedActorAppearance(
            base: base,
            chain: chain,
            isFemale: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.isFemale, source: $0.formID)
            },
            race: race(in: npcs, flag: .useTraits),
            voiceType: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.voiceType, source: $0.formID)
            },
            wornArmor: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.wornArmor, source: $0.formID)
            },
            headParts: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.headParts, source: $0.formID)
            },
            hairColor: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.hairColor, source: $0.formID)
            },
            defaultOutfit: resolveField(in: npcs, flag: .useInventory) {
                ActorSourcedField(value: $0.defaultOutfit, source: $0.formID)
            },
            weight: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.weight ?? 50, source: $0.formID)
            }.value,
            height: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.height ?? 1, source: $0.formID)
            }.value,
            skinTone: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.textureLighting, source: $0.formID)
            }.value,
            faceTexture: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.headTexture, source: $0.formID)
            }.value,
            faceMorphs: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.faceMorphs, source: $0.formID)
            }.value,
            faceParts: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.faceParts, source: $0.formID)
            }.value,
            tintLayers: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(value: $0.details.tintLayers, source: $0.formID)
            }.value,
            usesOppositeSexAnimations: resolveField(in: npcs, flag: .useTraits) {
                ActorSourcedField(
                    value: $0.flags.contains(.oppositeSexAnimations), source: $0.formID
                )
            }.value
        )
        appearance.sleepOutfit = resolveField(in: npcs, flag: .useInventory) {
            ActorSourcedField(value: $0.details.sleepingOutfit, source: $0.formID)
        }.value
        appearance.bounds = npcs.first?.details.bounds
        return appearance
    }

    /// The same chain walk as `resolve(base:)`, resolving the stat fields instead of
    /// the appearance fields.
    public func resolveStats(base: FormID) throws -> ResolvedActorStats {
        let (npcs, _) = try resolveChain(base: base)
        return ResolvedActorStats(
            race: race(in: npcs, flag: .useTraits),
            statsRace: race(in: npcs, flag: .useStats),
            stats: resolveField(in: npcs, flag: .useStats) {
                ActorSourcedField(value: $0.stats, source: $0.formID)
            },
            autoCalculatesStats: resolveField(in: npcs, flag: .useStats) {
                ActorSourcedField(value: $0.autoCalculatesStats, source: $0.formID)
            },
            usesPlayerLevelMultiplier: resolveField(in: npcs, flag: .useStats) {
                ActorSourcedField(value: $0.flags.contains(.pcLevelMult), source: $0.formID)
            },
            bleedoutOverride: resolveField(in: npcs, flag: .useStats) {
                ActorSourcedField(
                    value: $0.flags.contains(.usesBleedoutOverride)
                        ? $0.stats.bleedoutOverride : nil,
                    source: $0.formID
                )
            }
        )
    }

    /// Resolves only the package-list field group. A local empty list remains
    /// authoritative unless `useAIPackages` explicitly delegates it.
    public func resolvePackages(base: FormID) throws -> ResolvedActorPackages {
        let (npcs, _) = try resolveChain(base: base)
        return ResolvedActorPackages(
            packages: resolveField(in: npcs, flag: .useAIPackages) {
                ActorSourcedField(value: $0.packages, source: $0.formID)
            },
            lists: resolveField(in: npcs, flag: .useDefPackList) {
                ActorSourcedField(
                    value: ActorPackageListIDs(
                        defaults: $0.details.defaultPackageList,
                        spectator: $0.details.spectatorOverride,
                        observeDeadBody: $0.details.observeDeadOverride,
                        guardWarn: $0.details.guardWarnOverride,
                        combat: $0.details.combatOverride
                    ),
                    source: $0.formID
                )
            }
        )
    }

    /// Resolves only the spell-list field group. A local empty list stays
    /// authoritative unless `useSpellList` delegates it.
    public func resolveSpells(base: FormID) throws -> ResolvedActorSpells {
        let (npcs, _) = try resolveChain(base: base)
        return ResolvedActorSpells(
            spells: resolveField(in: npcs, flag: .useSpellList) {
                ActorSourcedField(value: $0.spells, source: $0.formID)
            },
            perks: resolveField(in: npcs, flag: .useSpellList) {
                ActorSourcedField(value: $0.perks, source: $0.formID)
            },
            race: race(in: npcs, flag: .useTraits)
        )
    }

    /// Resolves the faction-membership field group and the AI attributes beside it.
    /// A local empty list stays authoritative unless `useFactions` delegates it; the
    /// AIDT delegates on `useAIData`.
    public func resolveFactions(base: FormID) throws -> ResolvedActorFactions {
        let (npcs, chain) = try resolveChain(base: base)
        let isLeveled = chain.contains {
            if case .leveled = $0 { true } else { false }
        }
        return ResolvedActorFactions(
            factions: resolveField(in: npcs, flag: .useFactions) {
                ActorSourcedField(value: $0.factions, source: $0.formID)
            },
            aiData: resolveField(in: npcs, flag: .useAIData) {
                ActorSourcedField(value: $0.aiData, source: $0.formID)
            },
            crimeFactionField: resolveField(in: npcs, flag: .useFactions) {
                ActorSourcedField(value: $0.crimeFaction, source: $0.formID)
            },
            isUnique: !isLeveled && npcs.first?.flags.contains(.unique) == true
        )
    }

    /// The `NPC_` the last leveled hop chose, or `base` when the chain has no leveled list.
    public func leveledBase(of base: FormID) -> FormID? {
        guard let (_, chain) = attempt({ try resolveChain(base: base) }) else { return nil }
        for link in chain.reversed() {
            if case let .leveled(_, chosen) = link {
                return chosen
            }
        }
        return base
    }

    /// Walks TPLT links from `base`, rolling each LVLN hop by `roll(for:)`, until a
    /// record without a template.
    func resolveChain(
        base: FormID
    ) throws -> (npcs: [ActorBase], chain: [ActorChainLink]) {
        var npcs: [ActorBase] = []
        var chain: [ActorChainLink] = []
        var visited: Set<UInt32> = []
        var visitOrder: [FormID] = []
        var next: FormID? = base
        var referencedBy: FormID?
        let roll = roll(for: base)
        while let current = next {
            guard visited.insert(current.rawValue).inserted else {
                throw ActorResolveError.cycle(visitOrder + [current])
            }
            visitOrder.append(current)
            if let npc = actors[current.rawValue] {
                npcs.append(npc)
                chain.append(.npc(current))
                next = npc.template
                referencedBy = current
            } else if let list = leveledActors[current.rawValue] {
                guard let entry = leveling.actorEntry(list, roll: roll) else {
                    throw ActorResolveError.emptyLeveledList(
                        current, referencedBy: referencedBy
                    )
                }
                chain.append(.leveled(list: current, chosen: entry.reference))
                next = entry.reference
                referencedBy = current
            } else {
                throw ActorResolveError.missingTarget(current, referencedBy: referencedBy)
            }
        }
        return (npcs, chain)
    }

    /// A record delegates a field upward only while it has a template and its
    /// governing flag is set; a set flag without a template is inert. The
    /// last chain record always provides the field.
    func resolveField<Value>(
        in npcs: [ActorBase],
        flag: ActorBase.TemplateFlags,
        _ extract: (ActorBase) -> ActorSourcedField<Value>
    ) -> ActorSourcedField<Value> {
        for (index, npc) in npcs.enumerated() {
            let delegates = npc.template != nil
                && npc.templateFlags.contains(flag)
                && index < npcs.count - 1
            if !delegates {
                return extract(npc)
            }
        }
        // Unreachable for non-empty chains; resolveChain guarantees >= 1 NPC.
        return extract(npcs[npcs.count - 1])
    }
}

/// The player's race menu choices, laid over the `Player` record's appearance.
nonisolated public struct PlayerAppearanceOverride: Equatable, Sendable {
    public var race: FormID
    public var isFemale: Bool
    /// Empty keeps the record's head parts, unless `replacesHeadParts` is set.
    public var headParts: [FormID]
    /// The list stands even when empty: a race change that drops the actor's own face.
    public var replacesHeadParts = false
    public var hairColor: FormID?
    /// NAM9 slider values and NAMA part choices; see docs/skyrim/ui/race-menu.md.
    public var faceMorphs: [Float] = []
    public var faceParts: [Int32] = []
    public var tints: [PlayerAppearanceTint] = []
    /// NAM7, 0 to 100; nil keeps the record's.
    public var weight: Float?
    /// FTST, the complexion texture set; nil uses the race default.
    public var faceTexture: FormID?
    /// The body's skin colour. Nil keeps the record's `QNAM`.
    public var skinTone: SIMD3<Float>?

    public init(race: FormID, isFemale: Bool, headParts: [FormID], hairColor: FormID?) {
        self.race = race
        self.isFemale = isFemale
        self.headParts = headParts
        self.hairColor = hairColor
    }
}

/// One painted face layer: the race tint mask with this `TINI` index.
nonisolated public struct PlayerAppearanceTint: Equatable, Sendable {
    public var maskIndex: UInt16
    public var color: SIMD4<UInt8>
    /// 0 to 1.
    public var strength: Float

    public init(maskIndex: UInt16, color: SIMD4<UInt8>, strength: Float) {
        self.maskIndex = maskIndex
        self.color = color
        self.strength = strength
    }
}

nonisolated extension ResolvedActorAppearance {
    /// Each overridden field names the base record as its source.
    public func applying(_ override: PlayerAppearanceOverride) -> Self {
        Self(
            base: base, chain: chain,
            isFemale: ActorSourcedField(value: override.isFemale, source: base),
            race: ActorSourcedField(value: override.race, source: base),
            voiceType: voiceType, wornArmor: wornArmor,
            headParts: override.headParts.isEmpty && !override.replacesHeadParts
                ? headParts : ActorSourcedField(value: override.headParts, source: base),
            hairColor: override.hairColor.map { ActorSourcedField(value: $0, source: base) }
                ?? hairColor,
            defaultOutfit: defaultOutfit,
            weight: override.weight ?? weight,
            bounds: bounds,
            skinTone: override.skinTone ?? skinTone,
            faceTexture: override.faceTexture ?? faceTexture
        )
    }
}

nonisolated extension PlayerAppearanceOverride {
    /// An NPC's own face, as the race menu would describe it: its sliders, parts, tint
    /// layers, and complexion. Nil without a race. `TINV` is a percent.
    public init?(face appearance: ResolvedActorAppearance) {
        guard let race = appearance.race.value else { return nil }
        self.init(
            race: race, isFemale: appearance.isFemale.value, headParts: [],
            hairColor: appearance.hairColor.value
        )
        faceMorphs = appearance.faceMorphs
        faceParts = appearance.faceParts
        tints = appearance.tintLayers.compactMap { layer in
            guard let index = layer.index, let color = layer.color else { return nil }
            let percent = Float(layer.interpolation ?? 0)
            return PlayerAppearanceTint(maskIndex: index, color: color, strength: percent / 100)
        }
        faceTexture = appearance.faceTexture
        skinTone = appearance.skinTone
        weight = appearance.weight
    }

    /// `TINP` 6, the race mask whose layer colours the face and the body alike.
    public static let skinToneMaskType: UInt16 = 6
    /// The neutral grey of the skin blend: a layer at strength 0 gives it.
    static let neutralSkinTone: Float = 127

    /// The player's skin colour the race menu sets from the first skin tone layer:
    /// `C × v + 127.5 × (1 − v)`, cut to a whole byte. A race with no skin tone mask gives grey
    /// 128, and a
    /// face with no layer keeps the record's `QNAM` (docs/skyrim/ui/race-menu.md#opening-the-menu).
    public func skinToneLayerColour(masks: [RaceTintMask]) -> SIMD3<Float>? {
        let skinMasks = Set(
            masks.filter { $0.maskType == Self.skinToneMaskType }.compactMap(\.index)
        )
        guard !skinMasks.isEmpty else { return SIMD3(repeating: 128) / 255 }
        guard let layer = tints.first(where: { skinMasks.contains($0.maskIndex) }) else {
            return nil
        }
        return Self.raceMenuSkinTone(layer: layer.color, strength: layer.strength)
    }

    public static func raceMenuSkinTone(layer: SIMD4<UInt8>, strength: Float) -> SIMD3<Float> {
        let colour = SIMD3(Float(layer.x), Float(layer.y), Float(layer.z))
        let strength = min(max(strength, 0), 1)
        let mixed = colour * strength + SIMD3(repeating: 127.5) * (1 - strength)
        return simd_clamp(mixed, .zero, SIMD3(repeating: 255)).rounded(.down) / 255
    }

    // The body colour an NPC stores as `QNAM`: 127 + (layer - 127) × strength. This
    // fits all 2168 vanilla NPCs with a skin tone layer (docs/skyrim/ui/race-menu.md).

    public static func bodySkinTone(layer: SIMD4<UInt8>, strength: Float) -> SIMD3<Float> {
        let colour = SIMD3(Float(layer.x), Float(layer.y), Float(layer.z))
        let grey = SIMD3(repeating: neutralSkinTone)
        return (grey + (colour - grey) * min(max(strength, 0), 1)) / 255
    }

    /// Adds the race's default skin tone layer (`TIND` at its `TINV`) to a face that
    /// has none, so the face and body are not white or bare grey.
    public mutating func addDefaultSkinTone(
        masks: [RaceTintMask], colour: (FormID) -> SIMD4<UInt8>?
    ) {
        let skinMasks = masks.filter { $0.maskType == Self.skinToneMaskType }
        guard
            !tints.contains(where: { tint in skinMasks.contains { $0.index == tint.maskIndex } }),
            let mask = skinMasks.first, let index = mask.index,
            let preset = mask.defaultPreset, let id = preset.color, let rgba = colour(id)
        else { return }
        tints.insert(
            PlayerAppearanceTint(maskIndex: index, color: rgba, strength: preset.strength), at: 0
        )
    }
}

nonisolated extension ActorTemplateResolver {
    /// ZNAM after template inheritance. xEdit ties ZNAM to no template flag; the Creation
    /// Kit shows it on the AI Data tab, so it follows `useAIData`.
    public func resolveCombatStyle(base: FormID) throws -> ActorSourcedField<FormID?> {
        let (npcs, _) = try resolveChain(base: base)
        return resolveField(in: npcs, flag: .useAIData) {
            ActorSourcedField(value: $0.details.combatStyle, source: $0.formID)
        }
    }

    /// FULL after template inheritance. xEdit lists FULL under `useBaseData`.
    public func resolveName(base: FormID) throws -> ActorSourcedField<LString?> {
        let (npcs, _) = try resolveChain(base: base)
        return resolveField(in: npcs, flag: .useBaseData) {
            ActorSourcedField(value: $0.name, source: $0.formID)
        }
    }
}
