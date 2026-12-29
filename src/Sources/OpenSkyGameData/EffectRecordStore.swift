// The load-order records of visual and audio effects: image spaces and their
// modifiers, effect shaders, visual effects, addon nodes, explosions, debris,
// precipitation geometry, volumetric lighting, material objects, output models,
// reverbs, and art objects, lights, and water types. Built once off one `RecordIndex`. See
// docs/skyrim/formats/image-spaces.md.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct EffectRecordStore: Sendable {
    public static let recordTypes: Set<FourCC> = [
        "IMGS", "IMAD", "EFSH", "RFCT", "ADDN", "EXPL", "DEBR", "SPGD", "VOLI", "MATO",
        "SOPM", "REVB", "ARTO", "HAZD", "SNDR", "LIGH", "IPDS", "PROJ", "SPEL", "ENCH",
        "ACTI", "STAT", "MSTT", "TREE", "FURN", "MISC", "LVLI", "DOBJ", "WATR"
    ]

    public let imageSpaces: TypedRecordStore<ImageSpace>
    public let imageSpaceAdapters: TypedRecordStore<ImageSpaceAdapter>
    public let effectShaders: TypedRecordStore<EffectShader>
    public let visualEffects: TypedRecordStore<VisualEffect>
    public let addonNodes: TypedRecordStore<AddonNode>
    public let explosions: TypedRecordStore<Explosion>
    public let debris: TypedRecordStore<Debris>
    public let shaderParticles: TypedRecordStore<ShaderParticleGeometry>
    public let volumetricLighting: TypedRecordStore<VolumetricLighting>
    public let materialObjects: TypedRecordStore<MaterialObject>
    public let outputModels: TypedRecordStore<SoundOutputModel>
    public let reverbs: TypedRecordStore<ReverbParameters>
    public let artObjects: TypedRecordStore<ArtObject>
    /// The lights a magic effect places.
    public let lights: TypedRecordStore<LightRecord>
    /// The water types, for their open sound.
    public let waters: TypedRecordStore<WaterType>
    /// The default objects `IMLH`, `HSSD`, and `HFSD`: the low-health modifier and heartbeats.
    public let lowHealthModifier: ReferenceKey?
    public let slowHeartbeat: ReferenceKey?
    public let fastHeartbeat: ReferenceKey?
    /// The default object `IMID`, the blur behind the Tween, inventory, and magic menus.
    public let menuModifier: ReferenceKey?
    /// The default objects `MFSN` and `SFSN`: the sound of a failed cast, and of a failed shout.
    public let magicFailSound: ReferenceKey?
    /// `TKGS` and `TKTS`: Telekinesis takes an object, and throws one.
    public let telekinesisGrabSound: ReferenceKey?
    public let telekinesisThrowSound: ReferenceKey?
    public let shoutFailSound: ReferenceKey?
    /// `DOP3` and `DOP2`: the output models a voice line without its own uses, in the world
    /// and without a place (docs/skyrim/formats/sound-output-reverb.md#attenuation).
    public let dialogueModel3D: SoundOutputModel?
    public let dialogueModel2D: SoundOutputModel?
    /// `FMYS` and `FMNS`: the form lists of spells a rider on a flying mount may and may
    /// not cast.
    public let flyingMountAllowedSpells: ResolvedFormID?
    public let flyingMountRefusedSpells: ResolvedFormID?

    public init(index: RecordIndex) {
        imageSpaces = Self.store(index, "IMGS") { try ImageSpace(record: $0.record) }
        imageSpaceAdapters = Self.store(index, "IMAD") {
            try ImageSpaceAdapter(record: $0.record)
        }
        effectShaders = Self.store(index, "EFSH") { try EffectShader(record: $0.record) }
        visualEffects = Self.store(index, "RFCT") { try VisualEffect(record: $0.record) }
        addonNodes = Self.store(index, "ADDN") { try AddonNode(record: $0.record) }
        explosions = Self.store(index, "EXPL") {
            try Explosion(record: $0.record, localized: $0.localized)
        }
        debris = Self.store(index, "DEBR") { try Debris(record: $0.record) }
        shaderParticles = Self.store(index, "SPGD") {
            try ShaderParticleGeometry(record: $0.record)
        }
        volumetricLighting = Self.store(index, "VOLI") {
            try VolumetricLighting(record: $0.record)
        }
        materialObjects = Self.store(index, "MATO") { try MaterialObject(record: $0.record) }
        outputModels = Self.store(index, "SOPM") { try SoundOutputModel(record: $0.record) }
        reverbs = Self.store(index, "REVB") { try ReverbParameters(record: $0.record) }
        artObjects = Self.store(index, "ARTO") { try ArtObject(record: $0.record) }
        lights = Self.store(index, "LIGH") { try LightRecord(record: $0.record) }
        waters = Self.store(index, "WATR") { try WaterType(record: $0.record) }
        let defaults = DefaultObjectStore(index: index)
        lowHealthModifier = defaults.object(tag: "IMLH").map(ReferenceKey.init(resolved:))
        slowHeartbeat = defaults.object(tag: "HSSD").map(ReferenceKey.init(resolved:))
        fastHeartbeat = defaults.object(tag: "HFSD").map(ReferenceKey.init(resolved:))
        menuModifier = defaults.object(tag: "IMID").map(ReferenceKey.init(resolved:))
        telekinesisGrabSound = defaults.object(tag: "TKGS").map(ReferenceKey.init(resolved:))
        telekinesisThrowSound = defaults.object(tag: "TKTS").map(ReferenceKey.init(resolved:))
        magicFailSound = defaults.object(tag: "MFSN").map(ReferenceKey.init(resolved:))
        shoutFailSound = defaults.object(tag: "SFSN").map(ReferenceKey.init(resolved:))
        dialogueModel3D = defaults.object(tag: "DOP3").flatMap(outputModels.record(_:))?.record
        dialogueModel2D = defaults.object(tag: "DOP2").flatMap(outputModels.record(_:))?.record
        flyingMountAllowedSpells = defaults.object(tag: "FMYS")
        flyingMountRefusedSpells = defaults.object(tag: "FMNS")
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: Self.recordTypes))
    }

    /// An empty store, for a synthetic scene.
    public static let empty = EffectRecordStore(plugins: [])

    /// The identity a link written in `plugin` names, or nil for a null link.
    public func resolve(_ id: FormID?, fromPlugin plugin: String) -> ReferenceKey? {
        imageSpaces.index.resolvedID(id, fromPlugin: plugin).map { ReferenceKey(resolved: $0) }
    }

    /// The identity a link inside `record` names.
    public func resolve(_ id: FormID?, from record: ResolvedRecord<some Any>) -> ReferenceKey? {
        resolve(id, fromPlugin: record.sourcePlugin)
    }

    /// `key` in the load-order FormID space, which the impact and sound indexes use.
    public func loadOrderFormID(_ key: ReferenceKey) -> FormID? {
        guard case let .plugin(name, objectID) = key else { return nil }
        return imageSpaces.index.resolver(ofPlugin: FormIDResolver.loadOrderSpaceName)?
            .localFormID(of: ResolvedFormID(plugin: name, objectID: objectID))
    }

    /// The record type behind `key`, or nil when no indexed record has it.
    public func recordType(_ key: ReferenceKey) -> FourCC? {
        guard
            case let .plugin(name, objectID) = key,
            case let .record(indexed) = imageSpaces.index.lookup(
                ResolvedFormID(plugin: name, objectID: objectID)
            )
        else { return nil }
        return indexed.record.type
    }

    private static func store<Record: Sendable & EditorIdentified>(
        _ index: RecordIndex,
        _ type: FourCC,
        decode: (IndexedRecord) throws -> Record
    ) -> TypedRecordStore<Record> {
        TypedRecordStore(index: index, types: [type], decode: decode, editorID: \.editorID)
    }
}

/// A decoded record with an `EDID`.
nonisolated public protocol EditorIdentified {
    var editorID: String? { get }
}

nonisolated extension ImageSpace: EditorIdentified {}
nonisolated extension WaterType: EditorIdentified {}
nonisolated extension ImageSpaceAdapter: EditorIdentified {}
nonisolated extension EffectShader: EditorIdentified {}
nonisolated extension VisualEffect: EditorIdentified {}
nonisolated extension AddonNode: EditorIdentified {}
nonisolated extension LightRecord: EditorIdentified {}
nonisolated extension Explosion: EditorIdentified {}
nonisolated extension Debris: EditorIdentified {}
nonisolated extension ShaderParticleGeometry: EditorIdentified {}
nonisolated extension VolumetricLighting: EditorIdentified {}
nonisolated extension MaterialObject: EditorIdentified {}
nonisolated extension SoundOutputModel: EditorIdentified {}
nonisolated extension ReverbParameters: EditorIdentified {}
nonisolated extension ArtObject: EditorIdentified {}

nonisolated extension TypedRecordStore {
    /// The record a load-order identity names.
    public func record(_ key: ReferenceKey) -> ResolvedRecord<Record>? {
        guard case let .plugin(name, objectID) = key else { return nil }
        return record(ResolvedFormID(plugin: name, objectID: objectID))
    }
}
