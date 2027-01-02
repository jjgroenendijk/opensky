// A decapitated actor draws as two pieces of one look. The body keeps what is below the
// cut and wears the race's neck stump. The head keeps the face, hair, and helmet, and
// wears the head's gore cap. Both come from the race's `DNAM` armour
// (docs/skyrim/physics/ragdoll.md#decapitation).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

/// The two pieces a cut makes of one actor.
nonisolated public struct DecapitatedVisual: Equatable, Sendable {
    public let body: ResolvedActorVisual
    /// Nil when armour covers the race's head slot: the game builds no severed head then.
    public let head: ResolvedActorVisual?
}

nonisolated extension ResolvedActorVisual {
    /// Worn slots wholly above the cut. A piece that covers only these goes with the head.
    public static let headSideSlots: BodySlots = [
        .head, .hair, .longHair, .circlet, .ears, .decapitatedHead
    ]

    /// This look split at the neck. `gore` is the race's decapitation armour: its slot 51
    /// armature joins the body, its slot 50 armature the head. The face and head parts
    /// are drawn on both, each keeping its own side of their partitions.
    /// `headSlots` and `hairSlots` are the race's: covered, the first builds no head and the
    /// second hides the head's hair.
    public func decapitated(
        gore: [ResolvedBodyPart], headSlots: BodySlots? = nil, hairSlots: BodySlots? = nil
    ) -> DecapitatedVisual {
        var bodyPieces: [ResolvedBodyPart] = []
        var headPieces: [ResolvedBodyPart] = []
        for part in parts + gore {
            if !part.slots.isEmpty, part.slots.isSubset(of: Self.headSideSlots) {
                headPieces.append(part)
                continue
            }
            if part.slots.contains(.decapitate) {
                bodyPieces.append(part)
                continue
            }
            var lower = part
            lower.cut = DismemberCut(side: .body, keepsUnpartitioned: true)
            bodyPieces.append(lower)
            if part.slots.overlaps(Self.headSideSlots) {
                var upper = part
                upper.cut = DismemberCut(side: .head, keepsUnpartitioned: false)
                headPieces.append(upper)
            }
        }
        var body = replacing(parts: bodyPieces, attachments: attachments)
        body.headCut = DismemberCut(side: .body, keepsUnpartitioned: false)
        if let headSlots, equippedSlots.overlaps(headSlots) {
            return DecapitatedVisual(body: body, head: nil)
        }
        var head = replacing(parts: headPieces, attachments: [])
        head.headCut = DismemberCut(side: .head, keepsUnpartitioned: true)
        if let hairSlots, equippedSlots.overlaps(hairSlots) {
            head.headParts = HeadPartSet(
                parts: head.headParts.parts.filter { $0.partType != .hair },
                misses: head.headParts.misses
            )
        }
        return DecapitatedVisual(body: body, head: head)
    }

    fileprivate func replacing(
        parts: [ResolvedBodyPart], attachments: [ResolvedAttachment]
    ) -> ResolvedActorVisual {
        var copy = ResolvedActorVisual(
            appearance: appearance,
            skeletonPath: skeletonPath,
            skin: skin,
            equippedSlots: equippedSlots,
            parts: parts,
            attachments: attachments,
            usesRuntimeEquipment: usesRuntimeEquipment,
            faceGenMeshPath: faceGenMeshPath,
            faceGenTintPath: faceGenTintPath,
            skips: skips
        )
        copy.headParts = headParts
        copy.headSource = headSource
        copy.faceGenSurface = faceGenSurface
        copy.heightScale = heightScale
        copy.wornWeaponAdjust = wornWeaponAdjust
        return copy
    }
}

nonisolated extension ActorVisualResolver {
    /// The race armour addons are matched against: its `RNAM` armour race, which replaces
    /// the race itself, or the race (docs/skyrim/actors/actor-resolution.md).
    public func armourRace(of race: FormID) -> FormID {
        races[race.rawValue]?.details.armorRace ?? race
    }

    /// The race's decapitation armour (`RACE DNAM`) for one sex, when the game would cut
    /// with it: no fallback to the other sex, and one armature must fit the race's armour
    /// race and have a model for the sex (docs/skyrim/animation/idle-runtime.md#playback).
    public func decapitationArmour(race raceID: FormID?, female: Bool) -> Armor? {
        guard
            let raceID, let race = races[raceID.rawValue],
            let pair = race.details.decapitateArmors,
            let armorID = female ? pair.female : pair.male,
            let armor = armors[armorID.rawValue]
        else { return nil }
        let fitting = armourRace(of: raceID)
        let fits = armor.armatures.contains { id in
            guard
                let armature = armorAddons[id.rawValue],
                armature.primaryRace == fitting || armature.additionalRaces.contains(fitting)
            else { return false }
            let model = female ? armature.femaleModelPath ?? armature.maleModelPath
                : armature.maleModelPath
            return model?.isEmpty == false
        }
        return fits ? armor : nil
    }

    /// `visual` cut at the neck by its race's gore armour and head and hair slots.
    public func decapitate(_ visual: ResolvedActorVisual) -> DecapitatedVisual {
        let properties = visual.appearance.race.value
            .flatMap { races[$0.rawValue]?.details.properties }
        return visual.decapitated(
            gore: decapitationGore(for: visual),
            headSlots: properties?.headSlots, hairSlots: properties?.hairSlots
        )
    }

    /// `visual` with its race's decapitation armour on and the head uncut. The armour takes
    /// off the worn pieces whose slots it shares.
    public func wearingDecapitationArmour(_ visual: ResolvedActorVisual) -> ResolvedActorVisual {
        let gore = decapitationGore(for: visual)
        let taken = gore.reduce(into: BodySlots()) { $0.formUnion($1.slots) }
        return visual.replacing(
            parts: visual.parts.filter { part in
                guard case .outfit = part.origin else { return true }
                return !part.slots.overlaps(taken)
            } + gore,
            attachments: visual.attachments
        )
    }

    /// The decapitation armour as parts for this look, each with its own skin texture.
    /// Empty when the race gives none for the look's sex.
    public func decapitationGore(for visual: ResolvedActorVisual) -> [ResolvedBodyPart] {
        let female = visual.appearance.isFemale.value
        guard
            let raceID = visual.appearance.race.value,
            let armor = decapitationArmour(race: raceID, female: female)
        else { return [] }
        var seen: Set<UInt32> = []
        var skips: [AppearanceSkip] = []
        let selection = PartSelection(
            origin: .outfit(armor.formID), race: raceID, female: female, mask: nil
        )
        return bodyParts(of: armor, selection: selection, seen: &seen, skips: &skips).map {
            var part = $0.part
            part.skinTextures = skinTextures.ownSkinTextures(of: part.armature, female: female)
            return part
        }
    }
}
