// The game's one table from addon node index to ADDN, and how a node whose index is
// -1 or taken moves to another slot. Rule: docs/skyrim/formats/visual-effects.md#node-index-table.

nonisolated public enum AddonNodeTable {
    static let unassigned = UInt32.max

    /// Each node by the slot it ends up in. `nodes` must be in load order: the node
    /// that comes first keeps its index. A node without `DATA` takes no slot.
    public static func slots(of nodes: [AddonNode]) -> [UInt32: AddonNode] {
        var table: [AddonNode?] = []
        var firstEmpty = 0
        for node in nodes {
            guard let index = node.nodeIndex else { continue }
            if index != unassigned, Int(index) >= table.count {
                table += Array(repeating: nil, count: Int(index) - table.count + 1)
            }
            var slot = Int(index)
            if index == unassigned || table[slot] != nil {
                while firstEmpty < table.count, table[firstEmpty] != nil {
                    firstEmpty += 1
                }
                if firstEmpty == table.count { table.append(nil) }
                slot = firstEmpty
            }
            table[slot] = node
        }
        var slots: [UInt32: AddonNode] = [:]
        for (slot, node) in table.enumerated() {
            if let node { slots[UInt32(slot)] = node }
        }
        return slots
    }
}
