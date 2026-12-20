// Placed acoustic spaces: an `ASPC` reference with an `XPRM` box. While the player's body
// is inside one, its ambience and reverb apply (docs/skyrim/formats/acoustic-space.md).

import Foundation
import OpenSkyCells
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState

/// One placed acoustic space: its box, and the `ASPC` it applies.
struct AcousticSpaceBox {
    let reference: FormID
    let space: FormID
    let volume: TriggerVolume
}

/// Which box is current. Entering a box makes it current, so the box entered last wins
/// an overlap. Leaving the current box leaves no box current, even inside another one
/// (docs/skyrim/formats/acoustic-space.md#placed-acoustic-spaces).
struct AcousticSpaceOccupancy {
    private(set) var inside: [FormID] = []
    private(set) var current: AcousticSpaceBox?

    /// `boxes` are those that hold the player now, in reference order.
    mutating func update(holding boxes: [AcousticSpaceBox]) {
        let entered = boxes.filter { !inside.contains($0.reference) }
        if let latest = entered.last {
            current = latest
        } else if let current, !boxes.contains(where: { $0.reference == current.reference }) {
            self.current = nil
        }
        inside = boxes.map(\.reference)
    }
}

/// The boxes of each resident cell, found once per cell build.
struct AcousticSpaceBoxes {
    private var byCell: [CellSceneLocation: (sequence: UInt64, boxes: [AcousticSpaceBox])] = [:]

    mutating func boxes(
        of scene: CellScene, isSpace: (UInt32) -> Bool
    ) -> [AcousticSpaceBox] {
        guard let location = scene.location else { return [] }
        if let cached = byCell[location], cached.sequence == scene.stateSequence {
            return cached.boxes
        }
        let boxes = Self.find(in: scene.references, isSpace: isSpace)
        byCell[location] = (scene.stateSequence, boxes)
        return boxes
    }

    /// Drops the cells no longer resident.
    mutating func keep(_ locations: Set<CellSceneLocation>) {
        byCell = byCell.filter { locations.contains($0.key) }
    }

    /// The game always makes the volume a box, and at scale 1.
    static func find(
        in references: RuntimeReferenceIndex, isSpace: (UInt32) -> Bool
    ) -> [AcousticSpaceBox] {
        references.sortedEntries().compactMap { entry -> AcousticSpaceBox? in
            guard
                let placed = entry.placedReference, isSpace(placed.base.rawValue),
                let primitive = placed.primitive,
                let volume = TriggerVolume.placed(
                    reference: entry.key,
                    formID: entry.formID,
                    transform: MatrixMath.placement(
                        position: placed.placement.position,
                        rotation: placed.placement.rotation,
                        scale: 1
                    ),
                    geometry: .box(halfExtents: primitive.halfExtents)
                )
            else { return nil }
            return AcousticSpaceBox(reference: entry.formID, space: placed.base, volume: volume)
        }
    }
}

extension CellStreamer.AmbienceSteps {
    /// Follows the placed acoustic space boxes that hold the player's body, and emits a
    /// new ambience context when the current space changes.
    func updatePlacedAcousticSpace(_ capsule: PlayerCapsuleState?) {
        let events = streamer.events
        var holding: [AcousticSpaceBox] = []
        if let capsule, let isSpace = events.isAcousticSpaceBase {
            let query = TriggerCapsuleQuery(
                capsule: capsule.capsule, feetPosition: capsule.feetPosition
            )
            let scenes = streamer.interiorScene.map { [$0] }
                ?? Array(streamer.composition.cells.values)
            events.acousticBoxes.keep(Set(scenes.compactMap(\.location)))
            holding = scenes.flatMap { scene in
                events.acousticBoxes.boxes(of: scene, isSpace: isSpace)
                    .filter {
                        $0.volume.bounds.overlaps(query.bounds) && query.intersects($0.volume)
                    }
            }
        }
        events.acousticOccupancy.update(holding: holding)
        let found = events.acousticOccupancy.current?.space
        guard found != events.placedAcousticSpace else { return }
        events.placedAcousticSpace = found
        emitAmbienceContextIfNeeded()
    }
}
