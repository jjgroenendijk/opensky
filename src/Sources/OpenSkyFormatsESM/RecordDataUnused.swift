// Record fields the game does not use while it runs: the record's own form ID, list counts,
// layout markers, Creation Kit data, and fields older versions wrote. The gap report counts
// them as done (docs/skyrim/formats/unused-record-data.md).

import Foundation
public import OpenSkyFormatsCore

nonisolated public enum RecordDataUnusedReason: String, CaseIterable, Sendable {
    /// The record's own form ID or type, copied from its header. Stores key records by it.
    case recordIdentity
    /// The count of the list that follows it. The list itself holds the data.
    case listCount
    /// A version, a size, or an empty marker that says how the bytes after it are laid out.
    case layout
    /// Data only the Creation Kit shows or keeps, such as notes and editor colours.
    case editorOnly
    /// A field from an older version of the format that the game no longer reads.
    case legacy
    /// The game reads it and throws it away, or keeps it where no rule reads it.
    case droppedAtLoad
    /// The game keeps it, but the only rule that reads it never runs.
    case noEffect
    /// The game reads it while it runs, but OpenSky builds the same facts itself at load.
    case rebuiltAtLoad
}

nonisolated public enum RecordDataUnused: Sendable {
    /// Why the game does not use `field`, keyed `Type.Nested.field`, or nil when it does.
    public static func reason(forField field: String) -> RecordDataUnusedReason? {
        if let reason = fields[field] {
            return reason
        }
        let parts = field.split(separator: ".")
        return parts.count == 2 && parts[1] == "formID" ? .recordIdentity : nil
    }

    /// Why the game does not use `field` in any of `recordTypes`: the field's own reason, or
    /// the reason it is unused in those record types alone, as `LVLN` `COED` is.
    public static func reason(
        forField field: String, recordTypes: some Collection<FourCC>
    ) -> RecordDataUnusedReason? {
        if let reason = reason(forField: field) {
            return reason
        }
        guard
            let scoped = scopedFields[field], !recordTypes.isEmpty,
            recordTypes.allSatisfy(scoped.recordTypes.contains)
        else { return nil }
        return scoped.reason
    }

    /// A field the game uses in some record types and not in others.
    struct ScopedField: Sendable {
        let recordTypes: Set<FourCC>
        let reason: RecordDataUnusedReason
    }

    /// A leveled actor list ignores its entries' owner data; a leveled item list gives the
    /// owner to the item (docs/skyrim/formats/leveled-lists.md#owner-data).
    static let scopedFields: [String: ScopedField] = [
        "LeveledList.Entry.owner": ScopedField(recordTypes: ["LVLN"], reason: .droppedAtLoad),
        "LeveledList.Entry.ownerCondition": ScopedField(
            recordTypes: ["LVLN"], reason: .droppedAtLoad
        ),
        "LeveledList.Entry.condition": ScopedField(recordTypes: ["LVLN"], reason: .droppedAtLoad)
    ]

    /// Why the game does not use `bit` of the option set `type`, such as `TopicInfo.Flags`.
    public static func reason(forBit bit: UInt64, of type: String) -> RecordDataUnusedReason? {
        bits[type]?[bit]
    }

    /// Why the game does not use enum case `name` of `type`, such as `TopicInfo.FavorLevel`.
    public static func reason(forCase name: String, of type: String) -> RecordDataUnusedReason? {
        cases["\(type).\(name)"]
    }

    static let fields: [String: RecordDataUnusedReason] = names.reduce(into: [:]) {
        for name in $1.value {
            $0[name] = $1.key
        }
    }

    static let names: [RecordDataUnusedReason: [String]] = [
        .recordIdentity: ["LeveledList.recordType", "PlacedProjectile.recordType"],
        .listCount: [
            "CellExtras.waterVelocityCount",
            "CollisionLayer.interactablesCount",
            "ConstructibleObject.declaredComponentCount",
            "Container.declaredEntryCount",
            "DialogueTopic.declaredInfoCount",
            "IdleMarker.declaredIdleCount",
            "KeywordList.declaredCount",
            "LeveledList.declaredEntryCount",
            "MusicTrack.declaredConditionCount",
            "PackageDetails.IdleAnimations.declaredCount",
            "PlacedReferenceDetails.Room.linkedRoomCount",
            "PlacedReferenceDetails.waterVelocityCount",
            "PluginHeader.interiorCellCount",
            "RaceDetails.tintCount",
            "Quest.Alias.declaredItemCount",
            "StoryManagerNode.declaredQuestCount"
        ],
        .layout: [
            "CameraShot.dataSize",
            "Destructible.Stage.isClosed",
            "LockData.size",
            "MaterialObject.Properties.size",
            "NavmeshInfo.hasIslandData",
            "ShaderParticleGeometry.Properties.size",
            "Explosion.Properties.size",
            "PlacedReferenceDetails.Room.flags",
            "WorldspaceDetails.offsets",
            "PlacedReferenceDetails.Patrol.hasScriptMarker",
            "ScriptData.objectFormat",
            "ScriptData.version",
            "SoundDescriptor.descriptorType"
        ],
        .editorOnly: [
            "CollisionLayer.debugColor",
            "CollisionLayer.recordDescription",
            "Navmesh.baseObjects",
            "Navmesh.nonConnectors",
            "Navmesh.preferredConnectors",
            "PackageDetails.TemplateInput.isPublic",
            "DialogueView.showsAllText",
            "DialogueView.topicType",
            "PluginHeader.intv",
            "Quest.nextAliasID",
            "Quest.objectWindowFilter",
            "ScenePhase.editorWidth",
            "TopicInfo.Response.edits",
            "TopicInfo.Response.scriptNotes"
        ],
        .legacy: [
            "ActorAIData.unknown",
            "CellExtras.legacyFlags",
            "DialogueTopic.legacySubtype",
            "PluginHeader.masterData",
            "SoundMarker.legacyFNAM",
            "SoundMarker.legacySNDD",
            "TopicInfo.LegacyScriptBlock.header",
            "TopicInfo.LegacyScriptBlock.quest",
            "TopicInfo.legacyDialogueTab",
            "TopicInfo.legacyScriptBlocks",
            "WaterDetails.unusedMaterialID"
        ],
        .droppedAtLoad: [
            "ActorBaseDetails.unknownNAM5",
            "AcousticSpace.bounds",
            "AddonNode.bounds",
            "Armor.race",
            "Book.inventoryArt",
            "ArtObject.modelTextureHashes",
            "Climate.nightSkyTextureHashes",
            "CollisionLayer.name",
            "ColorForm.isNonPlayable",
            "Debris.Model.textureHashes",
            "LandTexture.havokFriction",
            "LandTexture.havokRestitution",
            "LeveledList.model",
            "MaterialObject.model",
            "MaterialType.havokDisplayColor",
            "ModelBaseDetails.movableStaticFlags",
            "ModelBaseDetails.TreeData.backAmplitude",
            "ModelBaseDetails.TreeData.backFrequency",
            "ModelBaseDetails.TreeData.frontAmplitude",
            "ModelBaseDetails.TreeData.frontFrequency",
            "ModelBaseDetails.TreeData.sideAmplitude",
            "ModelBaseDetails.TreeData.sideFrequency",
            "ProjectileDetails.modelTextureHashes",
            "ProjectileDetails.muzzleFlashTextureHashes",
            "Region.iconPath",
            "Region.objectData",
            "SoundOutputModel.leftovers",
            "StaticObject.distantLODModels",
            "Explosion.bounds",
            "Explosion.scriptData",
            "Hazard.bounds",
            "IdleMarker.bounds",
            "InventoryItemFields.iconPath",
            "ModelBaseDetails.markerColor",
            "ModelBaseDetails.markerEntryPoints",
            "Projectile.bounds",
            "SoundDescriptor.alternateFor",
            "SoundMarker.bounds",
            "RaceProperties.unknown",
            "RaceProperties.weight",
            "AcousticSpace.editorID",
            "ArtObject.bounds",
            "Debris.editorID",
            "DualCastData.bounds",
            "Enchantment.bounds",
            "Footstep.editorID",
            "Grass.bounds",
            "Grass.editorID",
            "Impact.editorID",
            "LeveledList.bounds",
            "LightingTemplate.editorID",
            "Location.editorColor",
            "MaterialObject.editorID",
            "Outfit.editorID",
            "PlacedReferenceDetails.LightData.unknown",
            "PlacedReferenceDetails.boundHalfExtents",
            "PlacedReferenceDetails.editorID",
            "PlacedReferenceDetails.headTrackingWeight",
            "PlacedReferenceDetails.isIgnoredBySandbox",
            "PlacedReferenceDetails.isMultiBoundPrimitive",
            "PlacedReferenceDetails.occlusionPlane",
            "Region.mapColor",
            "Scene.actorBehavior",
            "Scene.lastActionIndex",
            "SceneAction.name",
            "SceneActorBehavior.combat",
            "SceneActorBehavior.death",
            "SceneActorBehavior.dialogue",
            "SceneActorBehavior.observeCombat",
            "SoundOutputModel.editorID",
            "TextureSet.bounds",
            "TextureSet.editorID",
            "TopicInfo.editorID",
            "VolumetricLighting.editorID",
            "WaterType.editorID",
            "WorldspaceDetails.hdLODDiffuseTexture",
            "WorldspaceDetails.hdLODNormalTexture",
            "ArmorAddon.artObject",
            "BodyPart.name",
            "BodyPart.vatsTarget",
            "CharacterClass.description",
            "CombatStyle.allowsDualWieldingByHeader",
            "CombatStyle.unknownCSMD",
            "DialogueBranch.category",
            "Explosion.Properties.spawnProjectile",
            "Explosion.name",
            "Hazard.Properties.imageSpaceRadius",
            "Hazard.name",
            "HeadPart.name",
            "Location.horseMarker",
            "Location.worldRadius",
            "ModelBaseDetails.markerModelPath",
            "MovementType.animChangeThresholds",
            "PlacedReferenceDetails.WaterCurrentLink.unknown",
            "PluginHeader.author",
            "PluginHeader.description",
            "PluginHeader.overriddenForms",
            "Projectile.soundLevel",
            "RaceBodyPart.model",
            "RaceDetails.faceGenFaceClamp",
            "RaceDetails.faceGenMainClamp",
            "VoiceType.flags",
            "WaterDetails.material",
            "WaterDetails.name",
            "WaterDetails.relatedWaters"
        ],
        .noEffect: [
            "BodyPart.goreTargetBone",
            "BodyPart.ikStartNode",
            "BodyPartNodeData.damageMultiplier",
            "BodyPartNodeData.explodableDebrisScale",
            "BodyPartNodeData.explodableDecalCount",
            "BodyPartNodeData.explodableImpactDataSet",
            "BodyPartNodeData.limbReplacementScale",
            "BodyPartNodeData.severableDebrisScale",
            "BodyPartNodeData.severableDecalCount",
            "BodyPartNodeData.trackingMaxAngle",
            "MagicEffect.menuDisplayObject",
            "ModelBaseDetails.TreeData.leafFlexibility",
            "ModelBaseDetails.TreeData.trunkAmplitude",
            "ModelBaseDetails.TreeData.trunkFlexibility",
            "PlacedReferenceDetails.navmeshDoor",
            "MagicEffectData.spellmakingArea",
            "MagicItemHeader.menuDisplayObject",
            "PlacedReferenceDetails.LightData.endDistanceCap",
            "TopicInfo.favorLevel"
        ],
        .rebuiltAtLoad: [
            "Location.addedPersistentReferences",
            "Location.persistentReferences",
            "Location.removedPersistentReferences"
        ]
    ]
}

nonisolated extension RecordDataUnused {
    static let bits: [String: [UInt64: RecordDataUnusedReason]] = [
        "ActorBase.Flags": [
            0x4000: .droppedAtLoad, 0x20000: .droppedAtLoad, 0x200000: .droppedAtLoad,
            0x4000000: .droppedAtLoad, 0x1000_0000: .droppedAtLoad
        ],
        "ActorBase.TemplateFlags": [0x40: .droppedAtLoad],
        "Ammunition.Flags": [0x1: .droppedAtLoad],
        "Cell.Flags": [0x8: .droppedAtLoad, 0x40: .editorOnly],
        "CollisionLayer.Flags": [0x2: .noEffect],
        "DecalData.Flags": [
            0x10: .droppedAtLoad, 0x20: .droppedAtLoad, 0x40: .droppedAtLoad, 0x80: .droppedAtLoad
        ],
        "EncounterZone.Flags": [0x4: .noEffect],
        "Land.DataFlags": [0x8: .droppedAtLoad, 0x10: .droppedAtLoad, 0x400: .droppedAtLoad],
        "LightRecord.Flags": [0x1: .droppedAtLoad, 0x2000: .droppedAtLoad],
        "MusicType.Flags": [0x2: .noEffect],
        "NavmeshGeometry.TriangleFlags": [0x400: .noEffect, 0x800: .droppedAtLoad],
        "Package.GeneralFlags": [
            0x1: .noEffect, 0x8: .noEffect, 0x10: .noEffect, 0x20: .noEffect, 0x100: .noEffect,
            0x1000: .noEffect, 0x8000000: .noEffect, 0x2000_0000: .noEffect
        ],
        "PlacedReference.TeleportDestinationFlags": [0x1: .droppedAtLoad],
        "Projectile.Flags": [0x80: .droppedAtLoad, 0x200: .droppedAtLoad],
        "Quest.AliasFlags": [0x800: .droppedAtLoad],
        "Quest.Flags": [
            0x4: .droppedAtLoad, 0x10: .droppedAtLoad, 0x200: .droppedAtLoad, 0x400: .droppedAtLoad,
            0x1000: .droppedAtLoad
        ],
        "Race.Flags": [0x20: .noEffect],
        "RaceAttack.Flags": [0x8000_0000: .droppedAtLoad],
        "Scene.Flags": [0x4: .noEffect],
        "StoryManagerNode.Flags": [0x2: .noEffect],
        "SpellFlags": [
            0x10000: .droppedAtLoad, 0x40000: .droppedAtLoad, 0x400000: .droppedAtLoad
        ],
        "TextureSet.Flags": [0x2: .droppedAtLoad, 0x4: .droppedAtLoad],
        "TopicInfo.Flags": [0x1000: .droppedAtLoad, 0x4000: .noEffect],
        "VoiceType.Flags": [0x1: .droppedAtLoad, 0x2: .droppedAtLoad],
        "Weapon.Flags": [0x1: .droppedAtLoad, 0x10: .droppedAtLoad, 0x40: .droppedAtLoad],
        "Weapon.MoreFlags": [0x80: .noEffect, 0x100: .droppedAtLoad, 0x800: .droppedAtLoad],
        "Worldspace.ParentFlags": [0x20: .droppedAtLoad]
    ]

    static let cases: [String: RecordDataUnusedReason] = [
        "ArtType.enchantmentEffect": .droppedAtLoad,
        "ArtType.magicCasting": .droppedAtLoad,
        "ArtType.magicHitEffect": .droppedAtLoad,
        "Projectile.SoundLevel.loud": .droppedAtLoad,
        "Projectile.SoundLevel.normal": .droppedAtLoad,
        "Projectile.SoundLevel.silent": .droppedAtLoad,
        "Projectile.SoundLevel.veryLoud": .droppedAtLoad,
        "TopicInfo.FavorLevel.small": .noEffect,
        "TopicInfo.FavorLevel.medium": .noEffect,
        "TopicInfo.FavorLevel.large": .noEffect
    ]
}
