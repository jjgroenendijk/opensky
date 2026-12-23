// The Find procedure: the wait before it looks again, and a list in random order
// (docs/skyrim/ai/find-procedure.md).

import OpenSkyConditions
import OpenSkyWorldInterface

nonisolated extension PackageProcedureMachine {
    mutating func findWait() -> Float {
        let unit = Float(random.next() & 0xFFFF) / Float(UInt16.max)
        let range = Self.findRetrySeconds
        return range.lowerBound + unit * (range.upperBound - range.lowerBound)
    }

    /// The actor's own items stay first.
    mutating func shuffled(_ finds: [PackageFind]) -> [PackageFind] {
        var others = finds.filter { $0.place != .ownInventory }
        for last in others.indices.dropFirst().reversed() {
            others.swapAt(last, Int(random.next() % UInt64(last + 1)))
        }
        return finds.filter { $0.place == .ownInventory } + others
    }
}
