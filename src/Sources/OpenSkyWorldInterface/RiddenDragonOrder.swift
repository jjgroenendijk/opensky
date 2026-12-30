// The orders of a ridden dragon that can wait
// (docs/skyrim/world/dragon-riding.md#waiting-orders-and-the-travel-point).

nonisolated public enum RiddenDragonOrder: UInt8, CaseIterable, Sendable {
    case land = 1
    case flight = 2
    case returnToPoint = 3
}
