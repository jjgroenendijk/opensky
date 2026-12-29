// A texture set and a tint laid over a loaded model, as a head part's TNAM and
// color do, and per-shape texture sets, as a base record's MODS list does. The
// shader multiplies vertex color into the diffuse, so the tint goes into the
// vertex colors and needs no shader change.

import Foundation

nonisolated public struct ModelSurfaceOverride: Hashable, Sendable {
    /// Texture keys as `Material` spells them; nil keeps the model's own.
    public let diffuseTexture: String?
    public let normalTexture: String?
    /// Linear 0...1 RGB, multiplied into every vertex color.
    public let tint: SIMD3<Float>?
    /// Textures for single shapes, laid over the whole-model textures.
    public let shapes: [ShapeTextures]
    /// The actor's skin colour, the tint colour of skin-tint shapes only.
    public let skinTone: SIMD3<Float>?
    /// A texture set's FaceGen detail map (`TX04`), such as a complexion's.
    public let detailTexture: String?
    /// A FaceGen face tint, such as the player's tint layers; it turns on the face tint overlay.
    public var faceTintTexture: String?
    /// The race's skin texture set, laid over the skin-tint shapes only.
    public let skinTextures: SkinTextures?
    /// A static's directional material, laid over every lit shape.
    public let projected: ProjectedMaterial?
    /// A placed reference's `XALP` cutoff, 0 to 1, for shapes whose alpha flags take it.
    public let alphaCutoff: Float?
    /// A head part's hair colour, the tint colour of hair-tint shapes only.
    public var hairTint: SIMD3<Float>?
    /// A head part's solid tint flag: its FaceGen shapes draw as skin-tint shapes.
    public var solidTint = false
    /// The saved look of an overlay directional material, drawn as a second pass of each shape
    /// that takes it. `projected` then says where it lies.
    public var overlay: Material?
    /// Projected materials for the shapes with these names; the first match wins.
    public var shapeProjections: [ShapeProjection] = []
    /// The model of a placed light that is off. The NIF walk applies it, not `applied(to:)`.
    public var lightIsOff = false
    /// What an arrow or a bolt shows of its model. The NIF walk applies it too.
    public var ammunition: AmmunitionLook?

    /// The textures one named shape draws instead of its own.
    public struct ShapeTextures: Hashable, Sendable {
        public let shapeName: String
        public let diffuseTexture: String?
        public let normalTexture: String?

        public init(shapeName: String, diffuseTexture: String?, normalTexture: String?) {
            self.shapeName = shapeName
            self.diffuseTexture = diffuseTexture
            self.normalTexture = normalTexture
        }
    }

    /// An `ARMA NAM0`/`NAM1` texture set in NIF slot order: `TX03` fills slot 2 and
    /// `TX07` slot 7 (docs/skyrim/formats/armor.md).
    public struct SkinTextures: Hashable, Sendable {
        public let diffuse: String?
        public let normal: String?
        public let lightMask: String?
        public let specular: String?

        public init(diffuse: String?, normal: String?, lightMask: String?, specular: String?) {
            self.diffuse = diffuse
            self.normal = normal
            self.lightMask = lightMask
            self.specular = specular
        }

        var cacheKey: String {
            [diffuse, normal, lightMask, specular].map { $0 ?? "-" }.joined(separator: ",")
        }
    }

    public init(
        diffuseTexture: String?,
        normalTexture: String?,
        tint: SIMD3<Float>?,
        shapes: [ShapeTextures] = [],
        skinTone: SIMD3<Float>? = nil,
        detailTexture: String? = nil,
        faceTintTexture: String? = nil,
        skinTextures: SkinTextures? = nil,
        projected: ProjectedMaterial? = nil,
        alphaCutoff: Float? = nil
    ) {
        self.projected = projected
        self.alphaCutoff = alphaCutoff
        self.faceTintTexture = faceTintTexture
        self.skinTextures = skinTextures
        self.diffuseTexture = diffuseTexture
        self.normalTexture = normalTexture
        self.tint = tint
        self.shapes = shapes
        self.skinTone = skinTone
        self.detailTexture = detailTexture
    }

    /// `surface` with `skinTone` added, or nil when both are empty.
    public static func skinned(
        _ surface: ModelSurfaceOverride?, skinTone: SIMD3<Float>?
    ) -> ModelSurfaceOverride? {
        guard let skinTone else { return surface }
        var skinned = ModelSurfaceOverride(
            diffuseTexture: surface?.diffuseTexture, normalTexture: surface?.normalTexture,
            tint: surface?.tint, shapes: surface?.shapes ?? [], skinTone: skinTone,
            detailTexture: surface?.detailTexture, faceTintTexture: surface?.faceTintTexture,
            skinTextures: surface?.skinTextures, projected: surface?.projected,
            alphaCutoff: surface?.alphaCutoff
        )
        skinned.hairTint = surface?.hairTint
        skinned.solidTint = surface?.solidTint ?? false
        skinned.overlay = surface?.overlay
        return skinned
    }

    public var isEmpty: Bool {
        diffuseTexture == nil && normalTexture == nil && tint == nil && shapes.isEmpty
            && skinTone == nil && detailTexture == nil && faceTintTexture == nil
            && skinTextures == nil && projected == nil && alphaCutoff == nil
            && hairTint == nil && !solidTint && shapeProjections.isEmpty && !lightIsOff
            && ammunition == nil
    }

    /// Part of a mesh cache key: two overrides that draw alike key alike.
    public var cacheKey: String {
        let tint = tint.map(Self.colorKey) ?? "-"
        let skin = (skinTone.map { "|skin:" + Self.colorKey($0) } ?? "")
            + (detailTexture.map { "|detail:" + $0 } ?? "")
            + (faceTintTexture.map { "|facetint:" + $0 } ?? "")
            + (skinTextures.map { "|skintex:" + $0.cacheKey } ?? "")
            + (projected.map { "|" + $0.cacheKey } ?? "")
            + (overlay.map { "|overlay:\($0)" } ?? "")
            + (alphaCutoff.map { "|cutoff:\($0)" } ?? "")
            + (hairTint.map { "|hair:" + Self.colorKey($0) } ?? "")
            + (solidTint ? "|solid" : "") + (lightIsOff ? "|light-off" : "")
            + (ammunition.map { "|" + $0.cacheKey } ?? "")
            + shapeProjections.map { "|\($0.name):" + $0.projected.cacheKey }.joined()
        let shapes = shapes.map {
            "\($0.shapeName.lowercased())=\($0.diffuseTexture ?? "-"),\($0.normalTexture ?? "-")"
        }
        return "surface:\(diffuseTexture ?? "-")|\(normalTexture ?? "-")|\(tint)" + skin
            + (shapes.isEmpty ? "" : "|shapes:" + shapes.joined(separator: ";"))
    }

    private static func colorKey(_ color: SIMD3<Float>) -> String {
        unsafe String(format: "%.4f,%.4f,%.4f", color.x, color.y, color.z)
    }

    /// A shape with its own textures gets a material of its own, because other
    /// shapes may share the material it had.
    public func applied(to model: Model) -> Model {
        var meshes = model.meshes.map { tinted($0, by: tint) }
        // An overlay is a pass of its own, so the shape below keeps its own look.
        let shapeLayer = overlay == nil ? projected : nil
        var tracks = model.sequenceTracks
        var materials = model.materials.map { original in
            let material = solidTint && original.isFaceGen ? Self.skin(original) : original
            let skin = original.tintsSkin ? skinTextures : nil
            return Self.retextured(
                material,
                textures: Textures(
                    diffuse: skin?.diffuse ?? diffuseTexture,
                    normal: skin?.normal ?? normalTexture,
                    detail: detailTexture, faceTint: faceTintTexture,
                    lightMask: skin?.lightMask, specular: skin?.specular,
                    replacesTint: tint != nil, skinTone: material.tintsSkin ? skinTone : nil,
                    hairTint: material.tintsHair ? hairTint : nil
                ),
                projected: shapeLayer, alphaCutoff: alphaCutoff
            )
        }
        for index in meshes.indices {
            let mesh = meshes[index]
            guard
                let name = mesh.name?.lowercased(),
                let projection = shapeProjections.first(where: { $0.matches(name) }),
                materials.indices.contains(mesh.materialSlot)
            else { continue }
            materials.append(Self.retextured(
                materials[mesh.materialSlot], textures: .unchanged,
                projected: projection.projected, alphaCutoff: nil
            ))
            tracks.copy(slot: mesh.materialSlot, to: materials.count - 1)
            meshes[index] = Self.mesh(mesh, colors: mesh.colors, materialSlot: materials.count - 1)
        }
        for index in meshes.indices {
            let mesh = meshes[index]
            guard
                let name = mesh.name?.lowercased(),
                let swap = shapes.first(where: { $0.shapeName.lowercased() == name }),
                materials.indices.contains(mesh.materialSlot)
            else { continue }
            materials.append(Self.retextured(
                materials[mesh.materialSlot],
                textures: Textures(
                    diffuse: swap.diffuseTexture, normal: swap.normalTexture, detail: nil,
                    faceTint: nil, lightMask: nil, specular: nil
                ),
                projected: shapeLayer, alphaCutoff: alphaCutoff
            ))
            tracks.copy(slot: mesh.materialSlot, to: materials.count - 1)
            meshes[index] = Self.mesh(mesh, colors: mesh.colors, materialSlot: materials.count - 1)
        }
        layOverlay(over: &meshes, materials: &materials)
        var changed = Model(
            meshes: meshes,
            materials: materials,
            skippedShapeCount: model.skippedShapeCount,
            editorMarkerShapeCount: model.editorMarkerShapeCount
        )
        changed.sequenceTracks = tracks
        return changed
    }

    /// The texture paths one material takes instead of its own; nil keeps the material's.
    /// `replacesTint` drops the tint colour the NIF stores, and `skinTone` sets one.
    private struct Textures {
        static let unchanged = Self(
            diffuse: nil, normal: nil, detail: nil, faceTint: nil, lightMask: nil, specular: nil
        )

        let diffuse: String?
        let normal: String?
        let detail: String?
        let faceTint: String?
        let lightMask: String?
        let specular: String?
        var replacesTint = false
        var skinTone: SIMD3<Float>?
        var hairTint: SIMD3<Float>?
    }

    /// An actor's own colour replaces the tint colour the NIF stores. The skin tone
    /// stays a material colour, because the shader blends it unlike a vertex colour.
    private static func retextured(
        _ material: Material,
        textures: Textures,
        projected: ProjectedMaterial?,
        alphaCutoff: Float?
    ) -> Material {
        var shading = material.shading
        if let projected, material.effect == nil, !material.waterSurface {
            shading.projected = projected
        }
        if textures.replacesTint {
            shading.tintColor = nil
        }
        if let skinTone = textures.skinTone {
            shading.tintColor = skinTone
        }
        if let hairTint = textures.hairTint {
            shading.tintColor = hairTint
        }
        if let detail = textures.detail, material.isFaceGen {
            shading.detailTexture = detail
            shading.terms.insert(.faceDetail)
        }
        // A slot the model leaves empty keeps its term off, so only a used slot changes.
        if let lightMask = textures.lightMask, shading.glowTexture != nil {
            shading.glowTexture = lightMask
        }
        if let specular = textures.specular, shading.terms.contains(.specularMap) {
            shading.backLightTexture = specular
        }
        return Material(
            diffuseTexture: textures.diffuse ?? material.diffuseTexture,
            normalTexture: textures.normal ?? material.normalTexture,
            uvOffset: material.uvOffset,
            uvScale: material.uvScale,
            alpha: material.alpha,
            glossiness: material.glossiness,
            specularColor: material.specularColor,
            specularStrength: material.specularStrength,
            doubleSided: material.doubleSided,
            alphaBlend: material.alphaBlend,
            alphaTestThreshold: material.drawState.takesPlacedAlphaCutoff
                ? alphaCutoff ?? material.alphaTestThreshold : material.alphaTestThreshold,
            additiveBlend: material.additiveBlend,
            effect: material.effect,
            waterSurface: material.waterSurface,
            tintTexture: material.isFaceGen
                ? textures.faceTint ?? material.tintTexture : material.tintTexture,
            tintsSkin: material.tintsSkin,
            tintsHair: material.tintsHair,
            isFaceGen: material.isFaceGen,
            shading: shading,
            drawState: material.drawState,
            animation: material.animation
        )
    }
}

nonisolated extension ModelSurfaceOverride {
    /// This override with a placed reference's `XALP` cutoff byte; nil keeps it as it is.
    public func withAlphaCutoff(_ cutoff: UInt8?) -> ModelSurfaceOverride {
        guard let cutoff else { return self }
        var cut = ModelSurfaceOverride(
            diffuseTexture: diffuseTexture, normalTexture: normalTexture, tint: tint,
            shapes: shapes, skinTone: skinTone, detailTexture: detailTexture,
            faceTintTexture: faceTintTexture, skinTextures: skinTextures, projected: projected,
            alphaCutoff: Float(cutoff) / 255
        )
        cut.hairTint = hairTint
        cut.solidTint = solidTint
        cut.overlay = overlay
        return cut
    }

    /// A mesh without vertex colors draws white, so it gets the tint itself.
    private func tinted(_ mesh: Mesh, by tint: SIMD3<Float>?) -> Mesh {
        guard let tint else { return mesh }
        let factor = SIMD4<Float>(tint, 1)
        let colors = mesh.colors.isEmpty
            ? Array(repeating: factor, count: mesh.positions.count)
            : mesh.colors.map { $0 * factor }
        return Self.mesh(mesh, colors: colors, materialSlot: mesh.materialSlot)
    }

    static func mesh(_ mesh: Mesh, colors: [SIMD4<Float>], materialSlot: Int) -> Mesh {
        var changed = Mesh(
            name: mesh.name,
            transform: mesh.transform,
            positions: mesh.positions,
            normals: mesh.normals,
            tangents: mesh.tangents,
            bitangents: mesh.bitangents,
            uvs: mesh.uvs,
            colors: colors,
            indices: mesh.indices,
            materialSlot: materialSlot,
            skinning: mesh.skinning,
            billboard: mesh.billboard
        )
        changed.multiBound = mesh.multiBound
        return changed
    }
}

nonisolated extension ModelSurfaceOverride {
    /// A projected material for the shapes named `name`, or `name` and `-LargeRef`, in any
    /// case.
    public struct ShapeProjection: Hashable, Sendable {
        public let name: String
        public let projected: ProjectedMaterial

        public init(name: String, projected: ProjectedMaterial) {
            self.name = name.lowercased()
            self.projected = projected
        }

        /// `shape` is already lower case.
        public func matches(_ shape: String) -> Bool {
            shape == name || shape == name + "-largeref"
        }
    }
}
