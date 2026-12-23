// The search of a Find procedure (docs/skyrim/ai/find-procedure.md).

import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIPackageFindAdapter` reads from the session.
@MainActor
public protocol AIPackageFindHost: AnyObject, SendableMetatype {
    var crime: any CrimePort { get }
    var inventory: any InventoryPort { get }
    var packages: any PackagePort { get }
    var streamer: any CellStreamerPort { get }
}

struct AIPackageFindAdapter {
    let game: any AIPackageFindHost
    let references: AIPackageActsAdapter.References

    /// The references that match `selector`: first those the actor may take, then those that
    /// belong to someone else, each nearest to the actor first.
    func find(
        _ selector: Package.Target, for actor: ReferenceKey,
        around center: SIMD3<Float>, radius: Float
    ) -> [ReferenceKey] {
        if selector.kind != .objectID, selector.kind != .objectType {
            // It names one reference, which counts at any distance.
            let quest = game.packages.runtime?.holdingQuest(for: actor)
            return references.packageReference(selector, actor: actor, aliasQuest: quest)
                .map { [$0] } ?? []
        }
        let feet = references.packageMoves.packageActorPosition(actor) ?? center
        return references.residentPlaced(near: center, within: radius)
            .filter { $0.key != actor && matches($0, selector) }
            .compactMap { entry in candidate(entry, actor: actor, feet: feet) }
            .sorted { ($0.isOwned ? 1 : 0, $0.distance) < ($1.isOwned ? 1 : 0, $1.distance) }
            .map(\.key)
    }

    private struct Candidate {
        let key: ReferenceKey
        let isOwned: Bool
        let distance: Float
    }

    /// Nil for furniture that belongs to someone else, which a Find skips.
    private func candidate(
        _ entry: RuntimeReferenceEntry, actor: ReferenceKey, feet: SIMD3<Float>
    ) -> Candidate? {
        let isOwned = game.crime.crimeOwner(of: entry.key).map { owner in
            game.crime.crimeActor(actor).verdict(on: owner).isTheft
        } ?? false
        guard !isOwned || recordType(of: entry) != "FURN" else { return nil }
        let point = AIPackageMovesAdapter.Places.placedPosition(entry) ?? feet
        return Candidate(
            key: entry.key, isOwned: isOwned, distance: simd_distance(point, feet)
        )
    }

    private func matches(_ entry: RuntimeReferenceEntry, _ selector: Package.Target) -> Bool {
        let base = ConditionFunctions.baseForm(of: entry)
        guard selector.kind == .objectType else { return base == FormID(selector.value) }
        let items = game.inventory.runtime?.inventory.baselines.items
        var facts = PackageObjectFacts(item: base, items: items, recordType: recordType(of: entry))
        facts.isActor = entry.placedActor != nil
        facts.seatAnimations = Set(
            game.streamer.residentInteraction(reference: entry.formID)?
                .seats.map(\.animationType) ?? []
        )
        return PackageObjectType.matches(selector.value, facts)
    }

    private func recordType(of entry: RuntimeReferenceEntry) -> FourCC? {
        entry.placedReference
            .flatMap { game.streamer.placedRecords?.recordType(ofBase: $0.base) }
    }
}

extension PackageObjectFacts {
    /// What the record of an item or an object says.
    init(item: FormID, items: ItemDefinitionStore?, recordType: FourCC?) {
        self.init()
        self.recordType = recordType
        isFood = items?.ingestibles[item.rawValue]?.flags.contains(.food) == true
        weapon = items?.weapons[item.rawValue]?.animationType
    }
}
