// Harvesting a FLOR or TREE reference: roll its `PFPC` chance for the season, grant
// the produce on a yield, and set the harvested component. A failed roll still
// harvests the plant. It grows back when its cell resets (`WorldItemRuntime+CellReset`).
// See docs/skyrim/world/interaction.md.

import Foundation
import OpenSkyCrimeInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// Why a harvest wrote nothing.
nonisolated public enum HarvestError: Error, Equatable {
    case notHarvestable(FormID)
    case unknownReference(FormID)
    case alreadyHarvested(FormID)
    /// The base has no `PFIG`, or it names nothing the item index knows.
    case noProduce(FormID)
}

/// What one successful harvest granted.
nonisolated public struct HarvestOutcome: Equatable, Sendable {
    public let reference: ReferenceKey
    /// The stacks that entered the inventory: the produce, or its leveled pick.
    /// Empty when the season's roll failed.
    public let granted: [InventoryStack]
}

/// The season and day one harvest happens in.
nonisolated public struct HarvestMoment: Equatable, Sendable {
    /// Game days passed. Nil without a clock.
    public let day: Float?
    /// Nil without a clock; the season's chance then does not apply.
    public let season: HarvestSeason?
}

extension WorldItemRuntime {
    /// The stored harvest of the reference behind `interaction`. Nil for a
    /// reference no resident cell knows, or one never harvested.
    public func harvestState(of interaction: PlacedInteraction) -> ReferenceHarvestState? {
        guard let entry = references?.referenceEntry(formID: interaction.reference) else {
            return nil
        }
        return store.component(ReferenceHarvestState.self, for: entry.key)
    }

    /// Whether the plant behind `interaction` reads as harvested. It stays so until
    /// its cell resets.
    public func isHarvested(_ interaction: PlacedInteraction) -> Bool {
        harvestState(of: interaction)?.isHarvested ?? false
    }

    /// `interaction` without words when its plant is harvested or has no produce.
    public func labelled(_ interaction: PlacedInteraction) -> PlacedInteraction {
        guard
            interaction.action == .harvest,
            interaction.produce?.ingredient == nil || isHarvested(interaction)
        else { return interaction }
        var bare = interaction
        bare.hidesPrompt = true
        return bare
    }

    /// Rolls the season's chance, grants the produce `count` times over on a yield,
    /// and marks the plant harvested.
    /// - Throws: `HarvestError`, or `InventoryError.countOverflow`. Nothing is written then.
    @discardableResult
    public func harvest(
        _ interaction: PlacedInteraction,
        at moment: HarvestMoment,
        count: Int32 = 1
    ) throws -> HarvestOutcome {
        try Harvesting(owner: self).harvest(interaction, at: moment, count: count)
    }

    /// Clears the harvested component: the plant grows back now.
    func resetHarvest(_ interaction: PlacedInteraction) throws {
        guard let entry = references?.referenceEntry(formID: interaction.reference) else {
            throw HarvestError.unknownReference(interaction.reference)
        }
        store.reset(ReferenceHarvestState.componentKind, for: entry.key)
    }

    /// A number in [0, 100) from the plant and the day, so a harvest replays exactly.
    static func harvestRoll(_ key: ReferenceKey, day: Float?) -> Float {
        let dayBits = UInt64((day ?? 0).bitPattern)
        var seed: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in key.description.utf8 {
            seed = (seed ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        var generator = SplitMix64(seed: seed ^ dayBits)
        return Float.random(in: 0 ..< 100, using: &generator)
    }
}

extension WorldItemRuntime {
    /// Harvests ingredients from plants and creatures.
    struct Harvesting {
        let owner: WorldItemRuntime
    }
}

extension WorldItemRuntime.Harvesting {
    /// Rolls the season's chance, grants the produce `count` times over on a yield,
    /// and marks the plant harvested.
    /// - Throws: `HarvestError`, or `InventoryError.countOverflow`. Nothing is written then.
    @discardableResult
    func harvest(
        _ interaction: PlacedInteraction,
        at moment: HarvestMoment,
        count: Int32 = 1
    ) throws -> HarvestOutcome {
        guard interaction.action == .harvest else {
            throw HarvestError.notHarvestable(interaction.reference)
        }
        guard let entry = owner.references?.referenceEntry(formID: interaction.reference) else {
            throw HarvestError.unknownReference(interaction.reference)
        }
        if owner.isHarvested(interaction) {
            throw HarvestError.alreadyHarvested(interaction.reference)
        }
        let baselines = owner.inventory.baselines
        // A harvested plant's list rolls at the player's own level (CK "LeveledItem").
        let request = baselines.leveling.request(atLevel: baselines.leveling.playerLevel.level)
        let seed = LeveledListRoll.seed(text: "\(entry.key) \(moment.day ?? 0)")
        let produce = interaction.produce?.ingredient.map {
            baselines.expanded($0, count: max(1, count), request: request, seed: seed)
                .filter { baselines.items.definition($0.item) != nil }
        } ?? []
        guard !produce.isEmpty else { throw HarvestError.noProduce(interaction.base) }
        let yields = HarvestSeason.yields(
            chances: interaction.produce?.seasonalChance,
            season: moment.season,
            roll: WorldItemRuntime.harvestRoll(entry.key, day: moment.day)
        )
        let granted = yields ? produce : []
        try grant(granted, from: interaction, of: entry.key)
        owner.store.set(
            ReferenceHarvestState(isHarvested: true, harvestedOnDay: moment.day),
            for: entry.key,
            in: owner.references?.cellLocation(of: entry.key)
        )
        return HarvestOutcome(reference: entry.key, granted: granted)
    }

    /// Gives the player the produce. From an owned plant that is a theft: a plain ingredient
    /// has the plant's owner as its mark and gives one report, and a leveled harvest gives
    /// one report for each item and no mark (docs/skyrim/crime/bounty.md#what-is-a-theft).
    private func grant(
        _ stacks: [InventoryStack], from plant: PlacedInteraction, of key: ReferenceKey
    ) throws {
        let isLeveled = plant.produce?.ingredient
            .map(owner.inventory.baselines.isLeveled) ?? false
        for stack in stacks {
            let verdict = owner.verdict(on: key, item: stack.item)
            var copy = ItemCopy.plain
            if verdict.isTheft, !isLeveled {
                copy.owner = verdict.owner.flatMap { owner.crime?.ownerMark(for: $0) }
            }
            try owner.inventory.add(
                stack.item, count: stack.count, to: owner.player,
                stolen: verdict.isTheft && !isLeveled && copy.owner == nil,
                copies: Array(repeating: copy, count: Int(stack.count))
            )
            guard verdict.isTheft else { continue }
            let reports = isLeveled ? Array(repeating: Int32(1), count: Int(stack.count))
                : [stack.count]
            for count in reports {
                owner.crime?.reportPickUpTheft(
                    of: (stack.item, count), from: key, owner: verdict.owner, by: .player
                )
            }
        }
    }
}
