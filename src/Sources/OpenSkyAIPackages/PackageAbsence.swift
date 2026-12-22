// How long a simulated actor has been missing from the loaded cells before it counts as gone.

/// How long an actor has been missing from the resident cells. A walking actor leaves
/// residency for a few frames while it moves into the next cell, and for many more while a
/// grid shift queues cell builds; an absence shorter than both limits keeps its package.
nonisolated struct PackageAbsence: Equatable, Sendable {
    static let graceSeconds: Float = 1
    static let graceFrames = 120

    var seconds: Float = 0
    var frames = 0

    var isDeparture: Bool {
        seconds >= Self.graceSeconds && frames >= Self.graceFrames
    }
}
