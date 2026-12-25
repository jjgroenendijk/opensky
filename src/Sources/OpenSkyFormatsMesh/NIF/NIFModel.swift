// Flattens a parsed NIF into engine meshes: walks from the footer roots,
// composes local transforms, and decodes rigid or skinned shape leaves.
// Bad refs, cycles, or absurd depth throw `NIFError.malformed`, so the caller
// skips the asset. See docs/skyrim/formats/nif.md "Scene graph -> engine mesh".

import Foundation
public import OpenSkyFormatsCore
import simd

nonisolated extension NIFFile {
    /// Max parent-chain depth. Vanilla statics nest a handful of levels;
    /// anything deeper is malformed or hostile, not a real asset.
    private static let maxSceneGraphDepth = 64

    /// Flattens the block tree into drawable meshes with model-space
    /// transforms and deduplicated material slots. A bone attachment passes
    /// `keepingRoot`; see `walkParent(ofRoot:keepingRoot:)`.
    /// `damageStage` draws only the `BSDamageStage` nodes for that stage; nil is stage 0.
    public func model(
        skeleton: NIFSkeleton? = nil, keepingRoot: Bool = false, damageStage: Int? = nil
    ) throws -> Model {
        var flattener = try Flattener(file: self, skeleton: skeleton, keepingRoot: keepingRoot)
        flattener.damageStage = damageStage
        for root in roots {
            try flattener.walk(from: root)
        }
        return Model(
            meshes: flattener.meshes,
            materials: flattener.materials,
            skippedShapeCount: flattener.skippedShapeCount,
            editorMarkerShapeCount: flattener.editorMarkerShapeCount
        )
    }

    public struct Flattener: Sendable {
        public let file: NIFFile
        public let hierarchy: NIFNodeHierarchy
        public let skeleton: NIFSkeleton?
        public let keepingRoot: Bool
        public var meshes: [Mesh] = []
        /// The block index of each mesh, in `meshes` order.
        public var meshBlocks: [Int] = []
        public var materials: [Material] = []
        var slotIndexes: [FlattenerSlotKey: Int] = [:]
        public var skippedShapeCount = 0
        public var editorMarkerShapeCount = 0
        /// The destruction stage whose `BSDamageStage` nodes are drawn; nil draws them all.
        public var damageStage: Int?

        /// Types that carry drawable geometry rather than children.
        public static let shapeTypes: Set = [
            "BSTriShape", "BSSubIndexTriShape", "BSDynamicTriShape",
            NIFLegacyTriShape.typeName, NIFLegacyTriShape.lodTypeName
        ]

        /// A tree's bones hold the pose the game draws; its skin bind data can differ
        /// from it (docs/skyrim/formats/nif-skinning.md).
        var isTree: Bool { treeNode != nil }
        let treeNode: NIFTreeNode?

        public init(file: NIFFile, skeleton: NIFSkeleton?, keepingRoot: Bool = false) throws {
            self.file = file
            hierarchy = try file.nodeHierarchy(keepingRoot: keepingRoot)
            treeNode = try file.rootTreeNode()
            self.skeleton = skeleton
            self.keepingRoot = keepingRoot
        }

        public mutating func walk(from root: Int32) throws {
            var stack = NIFGraphStack(
                root: root, parent: file.walkParent(ofRoot: root, keepingRoot: keepingRoot)
            )
            while let visit = stack.next() {
                guard visit.ref >= 0 else { continue } // -1 = null ref
                let index = Int(visit.ref)
                guard index < file.blocks.count else {
                    throw NIFError.malformed(
                        "block ref \(visit.ref) out of range (\(file.blocks.count) blocks)"
                    )
                }
                guard visit.depth <= NIFFile.maxSceneGraphDepth else {
                    throw NIFError.malformed(
                        "scene graph deeper than \(NIFFile.maxSceneGraphDepth)"
                    )
                }
                guard stack.enter(index) else {
                    throw NIFError.malformed("scene graph cycle at block \(index)")
                }

                let block = file.blocks[index]
                if
                    NIFNode.traversedTypes.contains(block.typeName)
                    || block.typeName == NIFSwitchNode.typeName
                {
                    // The file hides every damage stage; the one the reference is at shows.
                    let isChosenStage = block.typeName == NIFRangeNode.damageStageType
                    guard
                        let node = try drawableNode(block), isChosenStage || !node.object.isHidden,
                        !NIFCurrentPlane.isCurrentPlane(node.object.name) else { continue }
                    guard !node.object.isEditorMarker else {
                        editorMarkerShapeCount += 1
                        continue
                    }
                    let world = visit.parent * node.object.localTransform
                    stack.push(
                        children: node.children,
                        parent: world,
                        depth: visit.depth + 1,
                        billboard: NIFBillboard.mode(of: block).map {
                            NIFGraphStack.Billboard(transform: world, mode: $0)
                        } ?? visit.billboard,
                        multiBound: multiBound(of: block, node: world) ?? visit.multiBound
                    )
                } else if Self.shapeTypes.contains(block.typeName) {
                    try appendShape(block: block, index: index, below: visit)
                }
                // Any other type is a leaf we do not draw (collision, shader
                // properties, controllers…): subtree ends.
            }
        }

        /// The node a traversed block contributes, or `nil` for a subtree the
        /// flatten deliberately drops.
        private func drawableNode(_ block: NIFBlock) throws -> NIFNode? {
            let node = try NodeDraws(owner: self).drawableNode(block)
            return file.hidesFlame(node?.object.name) ? nil : node
        }

        /// The slot of the shape's material, added when it is new.
        private mutating func materialSlot(_ key: FlattenerSlotKey) throws -> Int {
            if let existing = slotIndexes[key] {
                return existing
            }
            var material = try resolveMaterial(key: key)
            if key.isDark, material.effect == nil {
                material.shading.emissiveColor = .zero
            }
            materials.append(material)
            slotIndexes[key] = materials.count - 1
            return materials.count - 1
        }

        private mutating func appendShape(
            block: NIFBlock,
            index: Int,
            below visit: NIFGraphStack.Pending
        ) throws {
            guard let shape = try file.triShape(of: block) else { return }
            guard !shape.object.isEditorMarker else {
                editorMarkerShapeCount += 1
                return
            }
            guard
                !shape.object.isHidden, !NIFCurrentPlane.isCurrentPlane(shape.object.name),
                try !isUndrawableShape(shape)
            else {
                skippedShapeCount += 1
                return
            }
            let geometry = try resolveGeometry(
                shape: shape,
                usesNodeReferencePose: block.typeName == "BSDynamicTriShape"
            )
            guard !geometry.positions.isEmpty, !geometry.indices.isEmpty else {
                skippedShapeCount += 1
                return
            }
            let key = FlattenerSlotKey(
                shaderPropertyBlock: shape.shaderPropertyRef >= 0
                    ? Int(shape.shaderPropertyRef) : nil,
                alphaPropertyBlock: shape.alphaPropertyRef >= 0
                    ? Int(shape.alphaPropertyRef) : nil,
                isDark: file.darkensShape(depth: visit.depth)
            )
            let slotIndex = try materialSlot(key)
            let transform = visit.parent * shape.object.localTransform
            var mesh = try Mesh(
                name: shape.object.name,
                transform: transform,
                positions: geometry.positions,
                normals: geometry.normals,
                tangents: geometry.tangents,
                bitangents: geometry.bitangents,
                uvs: geometry.uvs,
                colors: opacityColours(geometry.colors, shape: shape),
                indices: geometry.indices,
                materialSlot: slotIndex,
                skinning: geometry.skinning,
                lodIndexCounts: MeshLODLevels.indexCounts(
                    triangleCounts: shape.lodTriangleCounts, indexCount: geometry.indices.count
                ),
                billboard: geometry.skinning == nil ? visit.billboard.flatMap {
                    MeshBillboard(node: $0.transform, shape: transform, mode: $0.mode)
                } : nil
            )
            mesh.multiBound = geometry.skinning == nil ? visit.multiBound : nil
            let pieces = try mesh.splitByObjectLODSegment(file.largeReferenceSegments(
                of: block,
                at: index
            ))
            meshes += pieces
            meshBlocks += pieces.map { _ in index }
        }

        private func resolveGeometry(
            shape: NIFTriShape,
            usesNodeReferencePose: Bool
        ) throws -> FlattenerShapeGeometry {
            guard shape.skinRef >= 0 else {
                return FlattenerShapeGeometry(
                    positions: shape.positions,
                    normals: shape.normals,
                    tangents: shape.tangents,
                    bitangents: shape.bitangents,
                    uvs: shape.uvs,
                    colors: shape.colors,
                    indices: shape.indices,
                    skinning: nil
                )
            }
            return try resolveSkinnedGeometry(
                shape: shape,
                usesNodeReferencePose: usesNodeReferencePose,
                bakesNodePose: isTree
            )
        }
    }

    struct FlattenerShapeGeometry: Sendable {
        let positions: [SIMD3<Float>]
        let normals: [SIMD3<Float>]
        let tangents: [SIMD3<Float>]
        let bitangents: [SIMD3<Float>]
        let uvs: [SIMD2<Float>]
        let colors: [SIMD4<Float>]
        let indices: [UInt16]
        let skinning: MeshSkinning?
    }

    /// Dedup key: which shader/alpha property blocks a shape referenced.
    struct FlattenerSlotKey: Hashable, Sendable {
        let shaderPropertyBlock: Int?
        let alphaPropertyBlock: Int?
        /// The shape belongs to a light that is off.
        let isDark: Bool
    }
}

nonisolated extension NIFFile.Flattener {
    /// Resolves a shape's property refs into an engine Material. A water shader gives
    /// `Material.waterSurface`, a sky shader its unlit sky material. An undecodable
    /// effect or no ref gives `Material.fallback`.
    /// Out-of-range refs are malformed, same as the walk.
    private func resolveMaterial(key: NIFFile.FlattenerSlotKey) throws -> Material {
        try NodeDraws(owner: self).resolveMaterial(key: key)
    }

    private func lightingShader(
        _ block: NIFBlock
    ) throws -> (NIFLightingShaderProperty, NIFShaderTextureSet?) {
        let property = try NIFLightingShaderProperty(data: block.data, header: file.header)
        guard property.textureSetRef >= 0 else { return (property, nil) }
        let setBlock = try self.block(at: Int(property.textureSetRef))
        guard setBlock.typeName == "BSShaderTextureSet" else { return (property, nil) }
        return try (property, NIFShaderTextureSet(data: setBlock.data, header: file.header))
    }

    /// The shader's controllers on their own clock; nil when none moves or they fail.
    private func shaderAnimation(_ key: NIFFile.FlattenerSlotKey) -> MaterialAnimation? {
        key.shaderPropertyBlock.flatMap { element in
            attempt { try NIFShaderAnimation.animation(ofShader: element, file: file) }
        }
    }
}

nonisolated extension NIFFile {
    static let effectShaderType = "BSEffectShaderProperty"
    static let waterShaderType = "BSWaterShaderProperty"
}

nonisolated extension NIFFile.Flattener {
    /// A lit shape uses its vertex colour and alpha only when its flags say so. A
    /// Tree_Anim shape keeps its alpha too: there it is the wind weight.
    func opacityColours(_ colours: [SIMD4<Float>], shape: NIFTriShape) throws -> [SIMD4<Float>] {
        guard shape.shaderPropertyRef >= 0 else { return colours }
        let block = try block(at: Int(shape.shaderPropertyRef))
        guard block.typeName == "BSLightingShaderProperty" else { return colours }
        let shader = try NIFLightingShaderProperty(data: block.data, header: file.header)
        let (rgb, alpha) = (
            shader.usesVertexColors,
            shader.usesVertexAlpha || shader.isTreeAnimated
        )
        guard !rgb || !alpha else { return colours }
        return colours.map {
            SIMD4(rgb ? $0.x : 1, rgb ? $0.y : 1, rgb ? $0.z : 1, alpha ? $0.w : 1)
        }
    }

    /// The game draws no shape without a shader property (docs/skyrim/formats/nif.md). The
    /// static path has no texture-less effect look, so such effect shapes are skipped too.
    func isUndrawableShape(_ shape: NIFTriShape) throws -> Bool {
        guard shape.shaderPropertyRef >= 0 else { return true }
        let block = try block(at: Int(shape.shaderPropertyRef))
        guard
            block.typeName == NIFFile.effectShaderType,
            let effect =
            attempt({ try NIFEffectShaderProperty(data: block.data, header: file.header) })
        else { return false }
        return effect.sourceTexturePath == nil
    }

    /// The static path draws an effect shape with its source texture, palette, and
    /// alpha property, additive blends included.
    func effectMaterial(
        block: NIFBlock, alphaBlock: Int?, animation: MaterialAnimation? = nil
    ) throws -> Material {
        let effect = try NIFEffectShaderProperty(data: block.data, header: file.header)
        let alpha = try alphaProperty(at: alphaBlock)
        let fallback = Material.fallback
        let shading = alpha?.blending(effect.shading) ?? effect.shading
        // With blending off, a total alpha below 1 is blended all the same.
        let blends = alpha?.blendEnabled ?? false || shading.baseColor.w < 1
        return Material(
            diffuseTexture: effect.sourceTexturePath,
            normalTexture: nil,
            uvOffset: effect.uvOffset,
            uvScale: effect.uvScale,
            alpha: fallback.alpha,
            glossiness: fallback.glossiness,
            specularColor: fallback.specularColor,
            specularStrength: 0,
            doubleSided: effect.isDoubleSided,
            alphaBlend: blends,
            alphaTestThreshold: (alpha?.testEnabled ?? false) ? alpha?.testThreshold : nil,
            additiveBlend: alpha?.additiveBlend,
            effect: shading,
            drawState: effect.drawState,
            animation: animation
        )
    }

    private func alphaProperty(at index: Int?) throws -> NIFAlphaProperty? {
        guard let index else { return nil }
        let block = try block(at: index)
        guard block.typeName == "NiAlphaProperty" else { return nil }
        return try NIFAlphaProperty(data: block.data, header: file.header)
    }
}

extension NIFFile.Flattener {
    /// Builds the drawable of a node and resolves its material.
    nonisolated struct NodeDraws {
        let owner: NIFFile.Flattener

        func drawableNode(_ block: NIFBlock) throws -> NIFNode? {
            let file = owner.file
            if block.typeName == NIFSwitchNode.typeName {
                return try NIFSwitchNode(data: block.data, header: file.header).activeNode
            }
            // A reference no hit has damaged is at stage 0.
            if block.typeName == NIFRangeNode.damageStageType {
                var reader = BinaryReader(block.data)
                let range = try NIFRangeNode(reader: &reader, header: file.header)
                return range.contains(stage: owner.damageStage ?? 0) ? range.node : nil
            }
            guard block.typeName == "BSMultiBoundNode" else {
                return try NIFNode(data: block.data, header: file.header)
            }
            let multi = try NIFMultiBoundNode(data: block.data, header: file.header)
            // Terrain LOD stores water in a sibling subtree. Water has its own
            // pipeline; drawing it as opaque geometry would cover land.
            guard multi.object.name?.uppercased() != "WATER" else { return nil }
            return NIFNode(object: multi.object, children: multi.children)
        }

        static func drawState(
            _ state: MaterialDrawState, alpha: NIFAlphaProperty?
        ) -> MaterialDrawState {
            var state = state
            state.takesPlacedAlphaCutoff = alpha?.takesPlacedCutoff ?? false
            return state
        }

        func resolveMaterial(key: NIFFile.FlattenerSlotKey) throws -> Material {
            let file = owner.file
            var shader: NIFLightingShaderProperty?
            var textures: NIFShaderTextureSet?
            if let index = key.shaderPropertyBlock {
                let block = try owner.block(at: index)
                if
                    block.typeName == NIFFile.effectShaderType,
                    let material = attempt({
                        try owner.effectMaterial(
                            block: block,
                            alphaBlock: key.alphaPropertyBlock,
                            animation: owner.shaderAnimation(key)
                        )
                    })
                {
                    return material
                }
                if block.typeName == NIFFile.waterShaderType {
                    return .waterSurface
                }
                if block.typeName == NIFSkyShaderProperty.typeName {
                    var reader = BinaryReader(block.data)
                    return try NIFSkyShaderProperty(reader: &reader, header: file.header).material
                }
                if block.typeName == "BSLightingShaderProperty" {
                    (shader, textures) = try owner.lightingShader(block)
                }
            }
            return try Self.material(
                shader, textures: textures,
                alpha: owner.alphaProperty(at: key.alphaPropertyBlock),
                animation: owner.shaderAnimation(key)
            )
        }

        /// The material of a lighting shader property; without one, the fallback's values.
        static func material(
            _ shader: NIFLightingShaderProperty?, textures: NIFShaderTextureSet?,
            alpha: NIFAlphaProperty? = nil, animation: MaterialAnimation? = nil
        ) -> Material {
            let fallback = Material.fallback
            // A refraction shape's slot 0 is the normal map that bends the scene.
            let refracts = shader?.isRefraction ?? false
            return Material(
                diffuseTexture: refracts ? nil : textures?.diffusePath,
                normalTexture: refracts ? textures?.diffusePath : textures?.normalPath,
                uvOffset: shader?.uvOffset ?? fallback.uvOffset,
                uvScale: shader?.uvScale ?? fallback.uvScale,
                alpha: shader?.alpha ?? fallback.alpha,
                glossiness: shader?.glossiness ?? fallback.glossiness,
                specularColor: shader?.specularColor ?? fallback.specularColor,
                specularStrength: shader?.specularStrength
                    ?? fallback.specularStrength,
                doubleSided: shader?.isDoubleSided ?? false,
                alphaBlend: alpha?.blendEnabled ?? false,
                alphaTestThreshold: (alpha?.testEnabled ?? false)
                    ? alpha?.testThreshold : nil,
                additiveBlend: alpha?.additiveBlend,
                tintTexture: shader?.isFaceGen == true ? textures?.faceTintPath : nil,
                tintsSkin: shader?.isSkinTint ?? false,
                tintsHair: shader?.shaderType == NIFLightingShaderType.hairTint,
                isFaceGen: shader?.isFaceGen ?? false,
                shading: shader?.surfaceShading(textures: textures) ?? .plain,
                drawState: drawState(shader?.drawState ?? .standard, alpha: alpha),
                animation: animation
            )
        }
    }
}
