// Projects a resolved actor visual onto the first-person rig, so one resolve serves both
// views. The skeleton becomes `PlayerBehaviorGraph.firstPersonRigPath`, each part uses its
// first-person model, and the FaceGen head goes. Only parts in the race's `BOD2` slots are
// placed (docs/skyrim/camera/first-person.md#equipment).

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

nonisolated extension ResolvedActorVisual {
    /// This visual as the first-person rig wears it.
    ///
    /// - Parameters:
    ///   - skeletonPath: the first-person NIF skeleton the arm meshes skin against, passed
    ///     in so a test can project onto a synthetic rig.
    ///   - raceSlots: the race's `BOD2` slots; nil places every part.
    public func firstPersonProjection(
        skeletonPath: String, raceSlots: BodySlots? = nil
    ) -> ResolvedActorVisual {
        var skips = skips
        var parts: [ResolvedBodyPart] = []
        for part in self.parts {
            if let raceSlots, part.slots.isDisjoint(with: raceSlots) {
                skips.append(AppearanceSkip(
                    subject: part.armature, reason: .notInFirstPersonSlots
                ))
                continue
            }
            guard let path = part.firstPersonModelPath else {
                skips.append(AppearanceSkip(
                    subject: part.armature, reason: .noFirstPersonModel
                ))
                continue
            }
            var shown = ResolvedBodyPart(
                origin: part.origin,
                armature: part.armature,
                modelPath: path,
                firstPersonModelPath: path,
                slots: part.slots
            )
            shown.blendsWeight = part.blendsWeight
            parts.append(shown)
        }
        return ResolvedActorVisual(
            appearance: appearance,
            skeletonPath: skeletonPath,
            skin: skin,
            equippedSlots: equippedSlots,
            parts: parts,
            attachments: attachments,
            usesRuntimeEquipment: usesRuntimeEquipment,
            // No head: the eye is inside it, and the vanilla first-person rig
            // carries no FaceGen geometry at all.
            faceGenMeshPath: nil,
            faceGenTintPath: nil,
            skips: skips
        )
    }
}
