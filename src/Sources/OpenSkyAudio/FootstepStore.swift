// Footstep records and tag -> sound resolution. The chain one step walks:
// graph event ("FootLeft") -> FSTP with that ANAM tag in the gait's FSTS list
// -> IPDS -> IPCT for the surface -> SNDR. ARMA.SNDD on the worn armatures picks
// the FSTS. A missing link ends the walk with nil, because vanilla fires far
// more footstep events than it has sounds for.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What a resolved footstep event turns into.
nonisolated public struct ResolvedFootstep: Equatable, Sendable {
    public let footstep: Footstep
    public let impact: Impact
    /// A resolution with no sound is nil instead, so this is never null.
    public let sound: FormID
}

/// The decal an impact leaves: the `TXST` diffuse and the `DODT` that sizes it.
nonisolated public struct ImpactDecal: Equatable, Sendable {
    /// Relative to `textures\`, as `TXST` stores it.
    public let diffusePath: String
    public let decal: DecalData
    /// The texture set's normal map. Without one the decal draws unlit
    /// (docs/skyrim/formats/land.md#txst).
    public var normalPath: String?
    /// The projectile's flight direction: its decal is square, and the impact model can
    /// follow it (docs/skyrim/rendering/decals.md#what-the-game-does). Nil for any other impact.
    public var direction: SIMD3<Float>?
    /// Only the impact's model shows, turned by `direction`.
    public var isLeftOut = false
    /// Only the decal shows, without the impact's model.
    public var isAlone = false
    /// Blood of the player's own hit: no limit but the one per actor holds it back.
    public var isForced = false
    /// The texture set's `TX04` height map, which gives a lit decal parallax.
    public var heightPath: String?
    /// `IPCT` `DATA`: the angle threshold in degrees, and the blood spacing divisor.
    public var angleThreshold: Float?
    public var placementRadius: Float?
    /// The specular exponent, or nil: a decal turns on specular at its shininess when that
    /// is above 1, unless its texture set has `DNAM` `0x1` (docs/skyrim/formats/land.md#txst).
    public var specularShininess: Float?
    /// `IPCT` `ENAM`: a second texture set drawn over this decal with the same shape.
    public var layer: DecalLayer?

    public init(diffusePath: String, decal: DecalData, normalPath: String? = nil) {
        self.diffusePath = diffusePath
        self.decal = decal
        self.normalPath = normalPath
    }
}

/// The second texture set of an impact decal.
nonisolated public struct DecalLayer: Equatable, Sendable {
    public let diffusePath: String
    public let normalPath: String?

    public init(diffusePath: String, normalPath: String? = nil) {
        self.diffusePath = diffusePath
        self.normalPath = normalPath
    }
}

nonisolated public final class FootstepStore {
    /// The set for an actor with no piece that names one. Vanilla has one (`00012F16`).
    public static let defaultSetEditorID = "DefaultFootstepSet"

    public let sets: [UInt32: FootstepSet]
    public let footsteps: [UInt32: Footstep]
    public let impactDataSets: [UInt32: ImpactDataSet]
    public let impacts: [UInt32: Impact]
    /// ARMA FormID -> FSTS FormID, from ARMA.SNDD, for armatures that name one.
    public let armatureSets: [UInt32: FormID]
    /// MATT PNAM links, so a surface missing from an impact table takes its parent's.
    public let materialParents: MaterialParents
    /// The TXSTs an IPCT `DNAM` names for its decal.
    public let textureSets: [UInt32: TextureSet]
    public let skippedRecords: SkippedRecords

    /// Nil when the plugin has no set named `defaultSetEditorID`.
    public private(set) var defaultSet: FootstepSet?

    convenience init(file: ESMFile) {
        self.init(loadOrder: LoadOrderPlugins(file: file))
    }

    public init(loadOrder: LoadOrderPlugins) {
        var skipped = SkippedRecords()
        sets = loadOrder.indexRecords(of: "FSTS", skipped: &skipped) { try FootstepSet(record: $0) }
        footsteps = loadOrder
            .indexRecords(of: "FSTP", skipped: &skipped) { try Footstep(record: $0) }
        impactDataSets = loadOrder.indexRecords(of: "IPDS", skipped: &skipped) {
            try ImpactDataSet(record: $0)
        }
        impacts = loadOrder.indexRecords(of: "IPCT", skipped: &skipped) { try Impact(record: $0) }
        armatureSets = loadOrder.indexRecords(of: "ARMA", skipped: &skipped) {
            try ArmorAddon(record: $0).footstepSound
        }
        textureSets = loadOrder.indexRecords(of: "TXST", skipped: &skipped) {
            try TextureSet(record: $0)
        }
        materialParents = MaterialParents(materials: Array(
            loadOrder.indexRecords(of: "MATT", skipped: &skipped) {
                try MaterialType(record: $0)
            }.values
        ))
        skippedRecords = skipped
        defaultSet = sets.values.first { $0.editorID == Self.defaultSetEditorID }
    }

    /// Test seam: built from decoded values rather than from a file.
    init(
        sets: [FootstepSet],
        footsteps: [Footstep],
        impactDataSets: [ImpactDataSet],
        impacts: [Impact],
        armatureSets: [FormID: FormID] = [:],
        materialParents: MaterialParents = .empty,
        textureSets: [TextureSet] = []
    ) {
        self.sets = Dictionary(
            uniqueKeysWithValues: sets.map { ($0.formID.rawValue, $0) }
        )
        self.footsteps = Dictionary(
            uniqueKeysWithValues: footsteps.map { ($0.formID.rawValue, $0) }
        )
        self.impactDataSets = Dictionary(
            uniqueKeysWithValues: impactDataSets.map { ($0.formID.rawValue, $0) }
        )
        self.impacts = Dictionary(
            uniqueKeysWithValues: impacts.map { ($0.formID.rawValue, $0) }
        )
        self.armatureSets = Dictionary(
            uniqueKeysWithValues: armatureSets.map { ($0.key.rawValue, $0.value) }
        )
        self.materialParents = materialParents
        self.textureSets = Dictionary(
            textureSets.map { ($0.formID.rawValue, $0) }, uniquingKeysWith: { $1 }
        )
        skippedRecords = SkippedRecords()
        defaultSet = sets.first { $0.editorID == Self.defaultSetEditorID }
    }

    public func set(_ id: FormID) -> FootstepSet? {
        sets[id.rawValue]
    }

    /// Every distinct set `armatures` name, in their order; `defaultSet` when none does.
    public func sets(forArmatures armatures: [FormID]) -> [FootstepSet] {
        var seen: Set<UInt32> = []
        let named = armatures.compactMap { armature -> FootstepSet? in
            guard
                let id = armatureSets[armature.rawValue], let set = set(id),
                seen.insert(id.rawValue).inserted
            else { return nil }
            return set
        }
        return named.isEmpty ? [defaultSet].compactMap(\.self) : named
    }

    /// Footstep annotations in vanilla clips that no `FSTP` tag matches. `resolve`
    /// compares whole tags, so they play nothing, as in the game.
    public static let unansweredTags: Set = [
        "frontfoot", "backfoot", "footfornt", "fottfront", "frootback", "foorright"
    ]

    /// True for a tag above, or a known tag with a line break after it, such as
    /// `FootBack\r`. `known` holds the `FSTP` tags in lower case.
    public static func isUnanswered(tag: String, known: Set<String>) -> Bool {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let padded = trimmed != tag.lowercased()
        return unansweredTags.contains(trimmed)
            || (padded && (known.contains(trimmed) || trimmed.hasPrefix("foot")))
    }

    /// Walks one graph event name to its sound. `material` is the MATT under
    /// the foot, tried with its parents; nil makes the impact table use its
    /// representative entry. The player's own step plays the impact's `NAM1` when it has one.
    public func resolve(
        tag: String,
        gait: FootstepGait,
        in set: FootstepSet,
        material: FormID? = nil,
        isPlayer: Bool = false
    ) -> ResolvedFootstep? {
        // No vanilla humanoid set repeats a tag in one gait, so the first wins.
        for id in set.footsteps(for: gait) {
            guard
                let footstep = footsteps[id.rawValue],
                footstep.tag?.caseInsensitiveCompare(tag) == .orderedSame
            else { continue }
            guard
                let dataSetID = footstep.impactDataSet,
                let dataSet = impactDataSets[dataSetID.rawValue],
                let impactID = dataSet.impact(forFirstOf: materialParents.chain(from: material)),
                let impact = impacts[impactID.rawValue],
                let sound = (isPlayer ? impact.secondarySound : nil) ?? impact.sound
            else { return nil }
            return ResolvedFootstep(footstep: footstep, impact: impact, sound: sound)
        }
        return nil
    }

    /// The decal `impact` leaves, or nil when it names no texture set with a
    /// diffuse, or no decal data. The IPCT's own `DODT` wins over the TXST's, unless its
    /// `DATA` flag sends it to the TXST's, or to the defaults when that has none.
    public func decal(of impact: Impact) -> ImpactDecal? {
        guard
            let id = impact.textureSet,
            let textureSet = textureSets[id.rawValue],
            let diffuse = textureSet.diffusePath,
            let decal = impact.effect?.usesTextureSetDecal == true
            ? textureSet.decal ?? .defaults : impact.decal ?? textureSet.decal
        else { return nil }
        var found = ImpactDecal(
            diffusePath: diffuse, decal: decal, normalPath: textureSet.normalPath
        )
        found.heightPath = textureSet.heightPath
        found.angleThreshold = impact.effect?.angleThreshold
        found.placementRadius = impact.effect?.placementRadius
        if !textureSet.flags.contains(.noSpecularMap), decal.shininess > 1 {
            found.specularShininess = decal.shininess
        }
        if
            let second = impact.secondaryTextureSet.flatMap({ textureSets[$0.rawValue] }),
            let path = second.diffusePath
        {
            found.layer = DecalLayer(diffusePath: path, normalPath: second.normalPath)
        }
        return found
    }

    /// Every tag one gait of a set answers to, in record order.
    public func tags(for gait: FootstepGait, in set: FootstepSet) -> [String] {
        set.footsteps(for: gait).compactMap { footsteps[$0.rawValue]?.tag }
    }
}
