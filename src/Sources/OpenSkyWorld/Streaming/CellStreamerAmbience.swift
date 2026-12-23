// Ambience-context emission: builds an `AmbienceContext` from the streamer
// state and fires `onAmbienceContextChanged` when it changes. Interior
// transitions (`apply(transition:)`) and exterior recenters (`update()`) both
// call `emitAmbienceContextIfNeeded()`.

import Foundation
import OpenSkyAudio
import OpenSkyCells
public import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyTerrain

/// Cheap identity for diff: only the fields that drive `AmbienceBed.resolve`.
/// The director's bed cache means equal keys never re-resolve.
nonisolated public struct AmbienceKey: Hashable, Sendable {
    let isInterior: Bool
    let interiorFormID: UInt32?
    let exteriorCenter: CellCoordinate?
    let regions: [UInt32]
    let acousticSpace: UInt32?
    var placedSpace: UInt32?
}

extension CellStreamer.AmbienceSteps {
    /// Resolves the streamer's current center cell into an ambience key, and
    /// emits a fresh `AmbienceContext` when it differs from the previous one.
    /// Called from update() and apply(transition:).
    public func emitAmbienceContextIfNeeded() {
        let key = currentAmbienceKey()
        guard key != streamer.events.lastEmittedAmbienceKey else { return }
        streamer.events.lastEmittedAmbienceKey = key
        streamer.events.onAmbienceContextChanged?(currentAmbienceContext(key: key))
    }

    /// Forces a re-emit on the next call. Used after a transition that swaps
    /// scenes without changing the key (e.g. an interior re-entered with the
    /// same FormID and a fresh ASPC resolution).
    public func invalidateAmbienceContext() {
        streamer.events.lastEmittedAmbienceKey = nil
        streamer.events.ambiencePlace = nil
    }

    private func currentAmbienceKey() -> AmbienceKey {
        var key = cellAmbienceKey()
        key.placedSpace = streamer.events.placedAcousticSpace?.rawValue
        return key
    }

    /// The place stays the one of the cell's entry, also when an acoustic space box ends.
    private func entryPlace() -> AmbiencePlace? {
        let cell = cellAmbienceKey()
        if let known = streamer.events.ambiencePlace, known.cell == cell {
            return known.place
        }
        let worldspace = streamer.composition.cells[streamer.grid.center]?.worldspace
        let place = worldspace.flatMap { worldspace in
            streamer.viewerPosition.map {
                AmbiencePlace(worldspace: worldspace, position: SIMD2($0.x, $0.y))
            }
        }
        streamer.events.ambiencePlace = (cell, place)
        return place
    }

    private func cellAmbienceKey() -> AmbienceKey {
        if let interiorScene = streamer.interiorScene {
            return AmbienceKey(
                isInterior: true,
                interiorFormID: interiorCellFormID(in: interiorScene),
                exteriorCenter: nil,
                regions: [],
                acousticSpace: interiorScene.acousticSpace?.rawValue
            )
        }
        let center = streamer.grid.center
        let scene = streamer.composition.cells[center]
        return AmbienceKey(
            isInterior: false,
            interiorFormID: nil,
            exteriorCenter: center,
            regions: scene?.regions.map(\.rawValue) ?? [],
            acousticSpace: nil
        )
    }

    private func currentAmbienceContext(key: AmbienceKey) -> AmbienceContext {
        let placed = key.placedSpace.map { FormID($0) }
        if key.isInterior {
            return AmbienceContext(
                regions: [],
                acousticSpace: key.acousticSpace.map { FormID($0) },
                isInterior: true,
                placedSpace: placed
            )
        }
        let regions = (streamer.composition.cells[streamer.grid.center]?.regions) ?? []
        return AmbienceContext(
            regions: regions,
            acousticSpace: nil,
            isInterior: false,
            placedSpace: placed,
            place: entryPlace()
        )
    }

    private func interiorCellFormID(in scene: CellScene) -> UInt32? {
        guard case let .interior(formID) = scene.location else { return nil }
        return formID.rawValue
    }
}
