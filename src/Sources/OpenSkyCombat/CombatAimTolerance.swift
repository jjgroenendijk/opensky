// How close a fighter turns toward its aim point before it counts as facing it
// (docs/skyrim/formats/actors.md#other-race-fields-in-the-game, aim angle tolerance).

nonisolated public enum CombatAimTolerance {
    /// `fCombatAngleTolerance`, in degrees.
    public static let minimumDegrees: Float = 1

    /// The larger of the race's aim angle tolerance and `minimumDegrees`.
    public static func degrees(raceAimAngle: Float?) -> Float {
        guard let raceAimAngle, raceAimAngle.isFinite else { return minimumDegrees }
        return max(raceAimAngle, minimumDegrees)
    }
}
