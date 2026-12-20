// The head parts an actor shows when its head is assembled instead of baked:
// race defaults, NPC overrides by part type, extra parts, and the race filter.
// Rules and sources: docs/skyrim/formats/head-parts.md, "Assembly".

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// Pure over raw-FormID tables of one plugin, like `ActorVisualResolver`.
nonisolated public struct HeadPartResolver: Sendable {
    let headParts: [UInt32: HeadPart]
    let formLists: [UInt32: FormList]
    let textureSets: [UInt32: TextureSet]
    let colors: [UInt32: ColorForm]

    init(
        headParts: [UInt32: HeadPart],
        formLists: [UInt32: FormList] = [:],
        textureSets: [UInt32: TextureSet] = [:],
        colors: [UInt32: ColorForm] = [:]
    ) {
        self.headParts = headParts
        self.formLists = formLists
        self.textureSets = textureSets
        self.colors = colors
    }

    /// What decides which parts an actor may wear and how they are coloured.
    public struct Look: Sendable {
        let race: FormID
        let isFemale: Bool
        /// The NPC's `HCLF`, then the race's for the sex.
        let hairColors: [FormID?]

        public init(race: FormID, isFemale: Bool, hairColors: [FormID?]) {
            self.race = race
            self.isFemale = isFemale
            self.hairColors = hairColors
        }
    }

    /// An NPC part replaces the race default of its type; misc parts add up.
    public func resolve(
        raceDefaults: [FormID],
        npcParts: [FormID],
        look: Look
    ) -> HeadPartSet {
        var misses: [HeadPartMiss] = []
        var chosen: [(HeadPart, HeadPartOrigin)] = []
        var defaultTypes = Set<HeadPart.PartType>()
        for id in raceDefaults {
            guard let part = accepted(id, look: look, misses: &misses) else { continue }
            let isRepeat = part.partType.map {
                HeadPart.singleRaceDefaultTypes.contains($0) && !defaultTypes.insert($0).inserted
            } ?? false
            if part.flags.contains(.isExtraPart) || isRepeat {
                misses.append(HeadPartMiss(reason: .notARaceDefault))
                continue
            }
            chosen.append((part, .raceDefault))
        }
        for id in npcParts {
            guard let part = accepted(id, look: look, misses: &misses) else { continue }
            if let type = part.partType, type != .misc {
                chosen.removeAll { $0.0.partType == type }
            }
            chosen.append((part, .npcOverride))
        }
        var result = Accumulator(misses: misses)
        for (part, origin) in chosen {
            expand(part, origin: origin, look: look, into: &result)
        }
        return HeadPartSet(parts: result.parts, misses: result.misses)
    }

    private struct Accumulator {
        var taken = Set<UInt32>()
        var parts: [ResolvedHeadPart] = []
        var misses: [HeadPartMiss]
    }

    private func accepted(
        _ id: FormID,
        look: Look,
        misses: inout [HeadPartMiss]
    ) -> HeadPart? {
        guard let part = headParts[id.rawValue] else {
            misses.append(HeadPartMiss(reason: .missingRecord))
            return nil
        }
        if
            let list = part.validRaces.flatMap({ formLists[$0.rawValue] }),
            !list.entries.contains(look.race)
        {
            misses.append(HeadPartMiss(reason: .wrongRace))
            return nil
        }
        guard part.fits(isFemale: look.isFemale) else {
            misses.append(HeadPartMiss(reason: .wrongSex))
            return nil
        }
        return part
    }

    /// Recursion depth is bounded by `taken`: each part enters once.
    private func expand(
        _ part: HeadPart,
        origin: HeadPartOrigin,
        look: Look,
        into result: inout Accumulator
    ) {
        guard result.taken.insert(part.formID.rawValue).inserted else {
            if origin == .extraPart {
                result.misses.append(HeadPartMiss(reason: .cycle))
            }
            return
        }
        if let path = part.model?.path, !path.isEmpty {
            result.parts.append(
                resolved(part, origin: origin, path: path, hairColors: look.hairColors)
            )
        } else if part.extraParts.isEmpty {
            // A part without a mesh may only group its extra parts.
            result.misses.append(HeadPartMiss(reason: .noModel))
        }
        for extra in part.extraParts {
            guard let next = accepted(extra, look: look, misses: &result.misses) else { continue }
            guard part.takes(asExtra: next) else {
                result.misses.append(HeadPartMiss(reason: .notAnExtraPart))
                continue
            }
            expand(next, origin: .extraPart, look: look, into: &result)
        }
    }

    private func resolved(
        _ part: HeadPart,
        origin: HeadPartOrigin,
        path: String,
        hairColors: [FormID?]
    ) -> ResolvedHeadPart {
        let textures = part.textureSet.flatMap { textureSets[$0.rawValue] }
        let color = ([part.color] + hairColors).lazy.compactMap(\.self)
            .compactMap { colors[$0.rawValue]?.color }.first
        // With no colour at all, a hair tint shape is black (docs/skyrim/formats/head-parts.md).
        let tint: SIMD3<Float> = color
            .map { 2 * SIMD3<Float>(Float($0.x), Float($0.y), Float($0.z)) / 255 } ?? .zero
        var resolved = ResolvedHeadPart(
            formID: part.formID,
            editorID: part.editorID,
            partType: part.partType,
            origin: origin,
            modelPath: path,
            diffuseTexture: textures?.diffusePath,
            normalTexture: textures?.normalPath,
            tint: tint,
            detailTexture: textures.flatMap { $0.paths.count > 4 ? $0.paths[4] : nil }
        )
        resolved.usesSolidTint = part.partType != .face && part.flags.contains(.usesSolidTint)
        return resolved
    }
}

nonisolated extension HeadPartSet {
    /// The face part drawn with a face texture set, such as an `FTST` complexion.
    public func withFaceTextures(_ set: TextureSet?) -> HeadPartSet {
        guard let set else { return self }
        let parts = parts.map { part -> ResolvedHeadPart in
            guard part.partType == .face else { return part }
            return ResolvedHeadPart(
                formID: part.formID, editorID: part.editorID, partType: part.partType,
                origin: part.origin, modelPath: part.modelPath,
                diffuseTexture: set.diffusePath ?? part.diffuseTexture,
                normalTexture: set.normalPath ?? part.normalTexture, tint: part.tint,
                detailTexture: set.paths.count > 4 ? set.paths[4] : part.detailTexture
            )
        }
        return HeadPartSet(parts: parts, misses: misses)
    }

    /// The eyes part drawn with `set`, as `Actor.SetEyeTexture` asks.
    public func withEyeTextures(_ set: TextureSet) -> HeadPartSet {
        let parts = parts.map { part -> ResolvedHeadPart in
            guard part.partType == .eyes else { return part }
            var eyes = ResolvedHeadPart(
                formID: part.formID, editorID: part.editorID, partType: part.partType,
                origin: part.origin, modelPath: part.modelPath,
                diffuseTexture: set.diffusePath ?? part.diffuseTexture,
                normalTexture: set.normalPath ?? part.normalTexture, tint: part.tint,
                detailTexture: part.detailTexture
            )
            eyes.faceTintTexture = part.faceTintTexture
            eyes.usesSolidTint = part.usesSolidTint
            return eyes
        }
        return HeadPartSet(parts: parts, misses: misses)
    }

    /// The same swap on a baked FaceGen head, whose eyes shape carries the eyes
    /// part's editor ID as its name (docs/skyrim/scripting/papyrus-session-natives.md).
    public func eyeSurface(_ set: TextureSet) -> ModelSurfaceOverride? {
        let shapes = parts.compactMap { part -> ModelSurfaceOverride.ShapeTextures? in
            guard part.partType == .eyes, let name = part.editorID else { return nil }
            return ModelSurfaceOverride.ShapeTextures(
                shapeName: name, diffuseTexture: set.diffusePath, normalTexture: set.normalPath
            )
        }
        guard !shapes.isEmpty else { return nil }
        return ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil, shapes: shapes
        )
    }
}
