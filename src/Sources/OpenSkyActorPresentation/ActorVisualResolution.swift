// Actor visual resolution: a template-resolved actor becomes skeleton, skin and
// outfit model paths with body-slot masking, and FaceGen paths. Skin: NPC_ or
// RACE WNAM -> ARMO -> ARMA; outfit: DOFT -> OTFT -> ARMO -> ARMA. A runtime
// equipped set replaces DOFT. A broken chain throws; a missing optional part is
// a reason-tagged skip. See docs/skyrim/actors/actor-resolution.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
public import OpenSkyRuntimeState
public import OpenSkyWorldInterface

/// Terminal visual-resolution failures.
nonisolated public enum ActorVisualError: Error, Equatable {
    /// RNAM absent after template resolution, or no such RACE record.
    case missingRace(FormID?, npc: FormID)
    /// Neither NPC_ WNAM nor RACE WNAM yields a decodable ARMO.
    case missingSkin(FormID?, npc: FormID)
    /// DOFT chain unusable; `item` is the INAM entry that broke (nil when
    /// the OTFT record itself is missing).
    case brokenOutfitChain(outfit: FormID, item: FormID?, reason: OutfitChainFailure)

    nonisolated public enum OutfitChainFailure: Equatable, Sendable {
        case missingOutfitRecord
        /// INAM entry is neither a known ARMO nor a known LVLI.
        case danglingItem
        case emptyLeveledList
        case leveledListCycle
    }
}

nonisolated extension ResolvedActorVisual {
    /// The look of the baked head. The game loads the face tint by the NPC's own path,
    /// whatever the mesh names (docs/skyrim/formats/nif-materials.md#skin-and-face-tints).
    var faceGenHeadSurface: ModelSurfaceOverride? {
        guard let tint = faceGenTintPath.flatMap(NIFShaderTextureSet.vfsKey(for:)) else {
            return faceGenSurface
        }
        var surface = faceGenSurface
            ?? ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        surface.faceTintTexture = tint
        return surface
    }

    /// The visual with a runtime presentation applied: the head source and the eyes.
    public func presenting(
        _ state: ActorPresentationState?, textureSets: [UInt32: TextureSet] = [:]
    ) -> ResolvedActorVisual {
        guard let state else { return self }
        var copy = self
        copy.headSource = state.headSource
        if let set = state.eyeTextureSet.flatMap({ textureSets[$0.rawValue] }) {
            copy.headParts = headParts.withEyeTextures(set)
            copy.faceGenSurface = headParts.eyeSurface(set)
        }
        return copy
    }
}

/// FaceGen paths: the defining plugin's lowercased name, then the 8-hex object ID
/// (docs/skyrim/formats/actors.md).
nonisolated public enum FaceGenPaths: Sendable {
    public static func mesh(for id: ResolvedFormID) -> String {
        "meshes\\actors\\character\\facegendata\\facegeom\\"
            + component(for: id) + ".nif"
    }

    public static func tint(for id: ResolvedFormID) -> String {
        "textures\\actors\\character\\facegendata\\facetint\\"
            + component(for: id) + ".dds"
    }

    private static func component(for id: ResolvedFormID) -> String {
        unsafe id.plugin.lowercased() + "\\" + String(format: "%08x", id.objectID)
    }
}

/// Resolves visuals against pre-built single-plugin record indexes
/// (raw-FormID keys, matching ActorTemplateResolver's convention).
nonisolated public struct ActorVisualResolver: Sendable {
    public let races: [UInt32: Race]
    public let armors: [UInt32: Armor]
    public let armorAddons: [UInt32: ArmorAddon]
    public let outfits: [UInt32: Outfit]
    public let leveledItems: [UInt32: LeveledList]
    /// Maps record FormIDs to (defining plugin, objectID) for FaceGen.
    public let formIDResolver: FormIDResolver
    /// Slot and model data for runtime-equipped items.
    public let equipment: EquipmentCatalog
    /// HDPT records named by NPC_ and RACE head-part lists. Only the expression TRI
    /// fields are decoded.
    public let headParts: [UInt32: HeadPart]
    /// FLST, TXST, and CLFM records the assembled head reads.
    public let formLists: [UInt32: FormList]
    public let textureSets: [UInt32: TextureSet]
    public let colors: [UInt32: ColorForm]
    /// Records `build` could not decode; they resolve as dangling.
    public private(set) var skippedRecords = SkippedRecords()
    /// The roll outfit lists go through, shared with the template resolver.
    public var leveling = LeveledListRoller()
    /// CSTY records, whose Equipment Score Mults pick a carried weapon.
    public var combatStyles: [UInt32: CombatStyle] = [:]
    /// The armour whose worn model hangs cloth on the actor: the default object "Verlet
    /// Cape" (`DOBJ` `AIVC`), nil without Dawnguard (docs/skyrim/actors/cape-cloth.md).
    public var verletCapeArmor: FormID?
    /// `sVerletCape`: the object of that model the cloth starts on.
    public var verletCapeNode = ClothSettings.vanilla.capeNode

    var outfitter: ActorOutfitResolver {
        ActorOutfitResolver(
            armors: armors, outfits: outfits, leveledItems: leveledItems,
            equipment: equipment, leveling: leveling, combatStyles: combatStyles, races: races
        )
    }

    var skinTextures: ActorSkinTextureReads {
        skinTextures(weight: ResolvedActorAppearance.defaultWeight)
    }

    /// The skin reads for a wearer of `weight` (0 to 100), which picks a swap list entry.
    func skinTextures(weight: Float) -> ActorSkinTextureReads {
        ActorSkinTextureReads(
            armorAddons: armorAddons, textureSets: textureSets, formLists: formLists,
            weight: weight
        )
    }

    public init(
        races: [UInt32: Race],
        armors: [UInt32: Armor],
        armorAddons: [UInt32: ArmorAddon],
        outfits: [UInt32: Outfit],
        leveledItems: [UInt32: LeveledList],
        formIDResolver: FormIDResolver,
        equipment: EquipmentCatalog = EquipmentCatalog(items: [:]),
        headParts: [UInt32: HeadPart] = [:],
        formLists: [UInt32: FormList] = [:],
        textureSets: [UInt32: TextureSet] = [:],
        colors: [UInt32: ColorForm] = [:]
    ) {
        self.races = races
        self.armors = armors
        self.armorAddons = armorAddons
        self.outfits = outfits
        self.leveledItems = leveledItems
        self.formIDResolver = formIDResolver
        self.equipment = equipment
        self.headParts = headParts
        self.formLists = formLists
        self.textureSets = textureSets
        self.colors = colors
    }

    static func build(
        from file: ESMFile,
        localized _: Bool,
        pluginName: String
    ) -> ActorVisualResolver {
        build(from: LoadOrderPlugins(file: file, name: pluginName))
    }

    /// Indexes every plugin's decodable RACE/ARMO/ARMA/OTFT/LVLI/HDPT records;
    /// a later override wins.
    public static func build(
        from loadOrder: LoadOrderPlugins,
        leveling: LeveledListRoller = LeveledListRoller()
    ) -> ActorVisualResolver {
        BodyBuild.build(from: loadOrder, leveling: leveling)
    }

    /// One actor's renderable inputs. A runtime `equipped` set replaces the DOFT
    /// outfit; without one, the outfit plus the picks from the `carried` items is worn.
    /// `roll` is the placed actor's leveled roll; nil rolls for the base.
    public func resolve(
        appearance: ResolvedActorAppearance,
        equipped: [FormID]? = nil,
        leftHand: LeftHandHold? = nil,
        roll: LeveledRoll? = nil,
        carried: CarriedItems = .none
    ) throws -> ResolvedActorVisual {
        var visual = try VisualResolve(owner: self).resolve(
            appearance: appearance,
            equipped: equipped,
            leftHand: leftHand,
            roll: roll,
            carried: carried
        )
        visual.decapitationArmour = decapitationArmour(
            race: appearance.race.value, female: appearance.isFemale.value
        )?.formID
        return visual
    }

    /// Every worn piece's race-compatible armatures, in ARMA DNAM draw order.
    private func wornParts(
        _ armors: [Armor],
        for wearer: (race: FormID, female: Bool),
        seen: inout Set<UInt32>,
        skips: inout [AppearanceSkip]
    ) -> [ResolvedBodyPart] {
        let (race, female) = wearer
        var candidates: [PrioritizedPart] = []
        for armor in armors {
            let selection = PartSelection(
                origin: .outfit(armor.formID), race: race, female: female, mask: nil
            )
            candidates += bodyParts(
                of: armor, selection: selection, seen: &seen, skips: &skips
            )
        }
        return Self.inDrawOrder(candidates)
    }

    /// Selection inputs shared by every armature of one ARMO. `mask`
    /// non-nil marks skin resolution: armatures overlapping the equipped
    /// slots are hidden instead of emitted.
    public struct PartSelection: Sendable {
        public let origin: ResolvedBodyPart.Origin
        public let race: FormID
        public let female: Bool
        public let mask: BodySlots?
    }

    /// Race-compatible armatures of one ARMO resolved to gendered model
    /// paths, each tagged with the ARMA DNAM draw priority arbitration needs.
    public func bodyParts(
        of armor: Armor,
        selection: PartSelection,
        seen: inout Set<UInt32>,
        skips: inout [AppearanceSkip]
    ) -> [PrioritizedPart] {
        BodyBuild(owner: self).bodyParts(
            of: armor,
            selection: selection,
            seen: &seen,
            skips: &skips
        )
    }
}

nonisolated extension ActorVisualResolver {
    /// The union of worn ARMO body slots — the mask that hides covered skin.
    /// An ARMO with no BOD2/BODT contributes nothing and says so.
    private static func slotMask(
        of armors: [Armor],
        skips: inout [AppearanceSkip]
    ) -> BodySlots {
        BodyBuild.slotMask(of: armors, skips: &skips)
    }

    public var headPartResolver: HeadPartResolver {
        HeadPartResolver(
            headParts: headParts, formLists: formLists, textureSets: textureSets, colors: colors
        )
    }

    /// The actor's own face texture set, else the race's default for the sex.
    func complexion(
        _ appearance: ResolvedActorAppearance, race: Race, female: Bool
    ) -> TextureSet? {
        let complexion = appearance.faceTexture ?? race.defaultFaceTexture(female: female)
        return complexion.flatMap { textureSets[$0.rawValue] }
    }

    /// Expression-bearing HDPT records for one resolved actor. RACE supplies
    /// the default head and mouth; NPC_ head parts supply the chosen eyes,
    /// brows, hair, facial hair and marks. FormID order stays deterministic.
    public func expressionHeadParts(for appearance: ResolvedActorAppearance) -> [HeadPart] {
        guard
            let raceID = appearance.race.value,
            let race = races[raceID.rawValue]
        else { return [] }
        let defaults = appearance.isFemale.value
            ? race.femaleHeadParts : race.maleHeadParts
        var seen = Set<UInt32>()
        return (defaults + appearance.headParts.value).compactMap { id in
            guard
                seen.insert(id.rawValue).inserted, let part = headParts[id.rawValue],
                part.expressionMorphPath != nil
            else {
                return nil
            }
            return part
        }
    }
}

nonisolated extension Race {
    /// The race's `DFTM` or `DFTF` face texture set.
    func defaultFaceTexture(female: Bool) -> FormID? {
        (female ? details.headData.female : details.headData.male).defaultFaceTexture
    }

    func defaultHairColor(female: Bool) -> FormID? {
        details.defaultHairColors.flatMap { female ? $0.female : $0.male }
    }
}

nonisolated extension ActorVisualResolver {
    /// FaceGen assets belong to the NPC_ that provides character-gen data: the traits
    /// source, as head parts ride the traits flag. Creature races bake no facegeom, and
    /// head-part-less humanoids (e.g. Nazeem) still do.
    func faceGenSource(
        of appearance: ResolvedActorAppearance,
        race: Race
    ) -> ResolvedFormID? {
        BodyBuild(owner: self).faceGenSource(of: appearance, race: race)
    }
}

extension ActorVisualResolver {
    /// Builds the visual and picks body parts and the face source.
    nonisolated struct BodyBuild {
        let owner: ActorVisualResolver

        static func build(
            from loadOrder: LoadOrderPlugins,
            leveling: LeveledListRoller = LeveledListRoller()
        ) -> ActorVisualResolver {
            var skipped = SkippedRecords()
            var resolver = ActorVisualResolver(
                races: loadOrder.indexRecordsInParallel(of: "RACE", skipped: &skipped) {
                    try Race(record: $0, localized: $1)
                },
                armors: ItemDefinitionStore.inheritingTemplates(
                    loadOrder.indexRecordsInParallel(of: "ARMO", skipped: &skipped) {
                        try Armor(record: $0, localized: $1)
                    }
                ),
                armorAddons: loadOrder.indexRecordsInParallel(of: "ARMA", skipped: &skipped) {
                    try ArmorAddon(record: $0)
                },
                outfits: loadOrder
                    .indexRecordsInParallel(of: "OTFT", skipped: &skipped) { try Outfit(record: $0)
                    },
                leveledItems: loadOrder.indexRecordsInParallel(of: "LVLI", skipped: &skipped) {
                    try LeveledList(record: $0)
                },
                formIDResolver: loadOrder.space,
                equipment: EquipmentCatalog.build(from: loadOrder),
                headParts: loadOrder.indexRecordsInParallel(of: "HDPT", skipped: &skipped) {
                    try HeadPart(record: $0, localized: $1)
                },
                formLists: loadOrder.indexRecordsInParallel(of: "FLST", skipped: &skipped) {
                    try FormList(record: $0)
                },
                textureSets: loadOrder.indexRecordsInParallel(of: "TXST", skipped: &skipped) {
                    try TextureSet(record: $0)
                },
                colors: loadOrder.indexRecordsInParallel(of: "CLFM", skipped: &skipped) {
                    try ColorForm(record: $0, localized: $1)
                }
            )
            resolver.combatStyles = loadOrder
                .indexRecordsInParallel(of: "CSTY", skipped: &skipped) {
                    try CombatStyle(record: $0)
                }
            resolver.skippedRecords = skipped
            resolver.leveling = leveling
            resolver.verletCapeArmor = DefaultObjectStore(plugins: loadOrder.files)
                .object(tag: "AIVC").flatMap { loadOrder.space.localFormID(of: $0) }
            return resolver
        }

        func bodyParts(
            of armor: Armor,
            selection: PartSelection,
            seen: inout Set<UInt32>,
            skips: inout [AppearanceSkip]
        ) -> [PrioritizedPart] {
            let armorAddons = owner.armorAddons
            let fitting = owner.armourRace(of: selection.race)
            var parts: [PrioritizedPart] = []
            var anyCompatible = false
            for armatureID in armor.armatures {
                guard let armature = armorAddons[armatureID.rawValue] else {
                    skips.append(AppearanceSkip(subject: armatureID, reason: .danglingArmature))
                    continue
                }
                guard
                    armature.primaryRace == fitting || armature.additionalRaces.contains(fitting)
                else { continue }
                anyCompatible = true
                // ARMA slots decide masking; fall back to the owning ARMO's
                // slots when the armature has no body template of its own.
                let slots = armature.bodyTemplate?.slots
                    ?? armor.bodyTemplate?.slots
                    ?? BodySlots()
                if let mask = selection.mask, slots.overlaps(mask) {
                    skips.append(AppearanceSkip(subject: armatureID, reason: .maskedByOutfit))
                    continue
                }
                guard seen.insert(armatureID.rawValue).inserted else {
                    skips.append(AppearanceSkip(subject: armatureID, reason: .duplicateArmature))
                    continue
                }
                // Gendered model with cross-gender fallback: many vanilla ARMAs
                // carry only MOD2 and the game shows it on both genders
                // (e.g. StormCloakBootsAA) — skip only when neither exists.
                let preferred = selection.female
                    ? armature.femaleModelPath
                    : armature.maleModelPath
                guard let path = preferred ?? armature.maleModelPath ?? armature.femaleModelPath
                else {
                    skips.append(AppearanceSkip(subject: armatureID, reason: .noModel))
                    continue
                }
                var part = ResolvedBodyPart(
                    origin: selection.origin, armature: armatureID,
                    modelPath: path,
                    firstPersonModelPath: armature.firstPersonModelPath(
                        female: selection.female
                    ),
                    slots: slots,
                    textureSwaps: owner.skinTextures.textureSwaps(
                        of: armature,
                        female: selection.female
                    )
                )
                part.blendsWeight = armature.blendsWeight(female: selection.female)
                parts.append(PrioritizedPart(
                    part: part, priority: armature.priority(female: selection.female)
                ))
            }
            if !anyCompatible {
                skips.append(AppearanceSkip(subject: armor.formID, reason: .noCompatibleArmature))
            }
            return parts
        }

        /// The weapon adjust of each worn addon, once for each slot that both the addon and
        /// its armour cover (docs/skyrim/animation/weapon-adjust.md).
        func weaponAdjust(of armors: [Armor], race: FormID) -> Float {
            let fitting = owner.armourRace(of: race)
            return armors.reduce(0) { total, armor in
                guard let worn = armor.bodyTemplate?.slots else { return total }
                let addons = armor.armatures.compactMap { owner.armorAddons[$0.rawValue] }
                    .filter { $0.primaryRace == fitting || $0.additionalRaces.contains(fitting) }
                return addons.reduce(total) { sum, addon in
                    let shared = (addon.bodyTemplate?.slots ?? BodySlots()).intersection(worn)
                    return sum + addon.weaponAdjust * Float(shared.rawValue.nonzeroBitCount)
                }
            }
        }

        static func slotMask(
            of armors: [Armor],
            skips: inout [AppearanceSkip]
        ) -> BodySlots {
            var mask = BodySlots()
            for armor in armors {
                if let slots = armor.bodyTemplate?.slots {
                    mask.formUnion(slots)
                } else {
                    skips.append(AppearanceSkip(subject: armor.formID, reason: .missingBodySlots))
                }
            }
            return mask
        }

        func faceGenSource(
            of appearance: ResolvedActorAppearance,
            race: Race
        ) -> ResolvedFormID? {
            let formIDResolver = owner.formIDResolver
            return race.flags.contains(.faceGenHead) ? formIDResolver
                .resolve(appearance.headParts.source) : nil
        }
    }
}

extension ActorVisualResolver {
    /// Resolves an actor's visual.
    nonisolated struct VisualResolve {
        let owner: ActorVisualResolver

        private func skin(
            of appearance: ResolvedActorAppearance, race: Race
        ) throws -> (FormID, Armor) {
            let skinID = appearance.wornArmor.value ?? race.defaultSkin
            guard let skinID, let skin = owner.armors[skinID.rawValue] else {
                throw ActorVisualError.missingSkin(skinID, npc: appearance.base)
            }
            return (skinID, skin)
        }

        func resolve(
            appearance: ResolvedActorAppearance,
            equipped: [FormID]? = nil,
            leftHand: LeftHandHold? = nil,
            roll: LeveledRoll? = nil,
            carried: CarriedItems = .none
        ) throws -> ResolvedActorVisual {
            guard
                let raceID = appearance.race.value,
                let race = owner.races[raceID.rawValue]
            else {
                throw ActorVisualError.missingRace(appearance.race.value, npc: appearance.base)
            }
            var skips: [AppearanceSkip] = []
            let female = appearance.isFemale.value
            let skeletonPath = female ? race.femaleSkeletonPath : race.maleSkeletonPath
            if skeletonPath == nil {
                skips.append(AppearanceSkip(subject: race.formID, reason: .noSkeletonForGender))
            }

            let worn = try equipped
                .map { owner.outfitter.wornEquipment($0, leftHand, of: appearance, skips: &skips) }
                ?? owner.outfitter.defaultEquipment(
                    of: appearance, roll: roll, carried: carried, skips: &skips
                )
            let equippedSlots = ActorVisualResolver.slotMask(of: worn.armors, skips: &skips)
            var seenArmatures: Set<UInt32> = []
            let wornSplit = owner.outfitter.heldArmour(owner.wornParts(
                worn.armors, for: (raceID, female), seen: &seenArmatures, skips: &skips
            ))
            var parts = wornSplit.parts

            let (skinID, skin) = try skin(of: appearance, race: race)
            let skinSelection = PartSelection(
                origin: .skin(skin.formID), race: raceID, female: female, mask: equippedSlots
            )
            // Skin armatures append after the ordered worn parts rather than
            // sorting among them: the naked body is priority 0, so ordering would
            // put it first, and what actually decides whether covered skin renders
            // at all is the equipped-slot mask above.
            parts += owner.bodyParts(
                of: skin, selection: skinSelection, seen: &seenArmatures, skips: &skips
            ).map(\.part)
            parts = owner.skinTextures(weight: appearance.weight).withSkinTextures(
                parts,
                skin: skin,
                race: owner.armourRace(of: raceID),
                female: female
            )

            let face = owner.faceGenSource(of: appearance, race: race)
            var visual = ResolvedActorVisual(
                appearance: appearance,
                skeletonPath: skeletonPath,
                skin: skinID,
                equippedSlots: equippedSlots,
                parts: parts,
                attachments: worn.attachments + wornSplit.attachments,
                usesRuntimeEquipment: equipped != nil,
                faceGenMeshPath: face.map(FaceGenPaths.mesh(for:)),
                faceGenTintPath: face.map(FaceGenPaths.tint(for:)),
                skips: skips
            )
            visual.heightScale = ActorHeight.scale(
                npcHeight: appearance.height, race: race, isFemale: female
            )
            visual.wornWeaponAdjust = BodyBuild(owner: owner)
                .weaponAdjust(of: worn.armors, race: raceID)
            if race.flags.contains(.faceGenHead) {
                visual.headParts = headParts(of: appearance, race: race, female: female)
            }
            return visual
        }

        private func headParts(
            of appearance: ResolvedActorAppearance, race: Race, female: Bool
        ) -> HeadPartSet {
            owner.headPartResolver.resolve(
                raceDefaults: female ? race.femaleHeadParts : race.maleHeadParts,
                npcParts: appearance.headParts.value,
                look: HeadPartResolver.Look(
                    race: race.formID, isFemale: female,
                    hairColors: [appearance.hairColor.value, race.defaultHairColor(female: female)]
                )
            )
            .withFaceTextures(owner.complexion(appearance, race: race, female: female))
        }
    }
}
