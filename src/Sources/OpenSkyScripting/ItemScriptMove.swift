// What a batch of journal entries did to the scripted item copies: which one came, went, or
// changed its holder. Pure: values in, values out.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldState

nonisolated struct ItemScriptMove: Equatable {
    /// The key the copy's instances go by.
    let key: ReferenceKey
    let item: FormID
    /// The reference the copy was before a pick-up.
    let source: ReferenceKey?
    /// Who had it before the batch. Nil when it was in no inventory.
    var old: ReferenceKey?
    /// Who has it after the batch.
    var new: ReferenceKey?
    /// The entry in which the last holder got it.
    var arrival: UInt64?

    /// The copies whose holder changed, in the order of their first entry.
    static func moves(in entries: [WorldStateJournalEntry]) -> [ItemScriptMove] {
        var order: [ReferenceKey] = []
        var moves: [ReferenceKey: ItemScriptMove] = [:]
        var tallies: [ReferenceKey: [ReferenceKey: Int]] = [:]
        for entry in entries where entry.kind == .itemCopies {
            let before = scripted(entry.oldValue)
            let after = scripted(entry.newValue)
            for (key, held) in before.merging(after, uniquingKeysWith: { $1 })
                .sorted(by: { $0.key < $1.key })
                where (before[key] == nil) != (after[key] == nil)
            {
                if moves[key] == nil {
                    order.append(key)
                }
                let known = moves[key]
                moves[key] = ItemScriptMove(
                    key: key, item: held.item, source: known?.source ?? held.source,
                    arrival: after[key] == nil ? known?.arrival : entry.sequence
                )
                tallies[key, default: [:]][entry.key, default: 0] += after[key] == nil ? -1 : 1
            }
        }
        return order.compactMap { key in
            guard var move = moves[key], let tally = tallies[key] else { return nil }
            move.old = tally.filter { $0.value < 0 }.keys.min()
            move.new = tally.filter { $0.value > 0 }.keys.min()
            return move.old == nil && move.new == nil ? nil : move
        }
    }

    /// Each scripted copy of one holder, by its key.
    static func scripted(
        _ value: WorldStateComponentValue?
    ) -> [ReferenceKey: (item: FormID, source: ReferenceKey?)] {
        var result: [ReferenceKey: (item: FormID, source: ReferenceKey?)] = [:]
        for (item, copies) in value?.value(as: ItemCopyState.self)?.copies ?? [:] {
            for copy in copies {
                guard let key = copy.script else { continue }
                result[key] = (FormID(item), result[key]?.source ?? copy.reference?.key)
            }
        }
        return result
    }
}
