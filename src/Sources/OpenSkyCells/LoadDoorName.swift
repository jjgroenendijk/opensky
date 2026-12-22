// The name a load door shows. See docs/skyrim/world/doors.md#load-doors and
// docs/skyrim/formats/weather.md#regn.

nonisolated public enum LoadDoorName {
    /// The name of a door into an interior, or of one with a transition name of its own.
    /// An interior's name, or else the worldspace's; nil keeps the door's own name.
    public static func resolve(
        cellName: String?, isInterior: Bool, worldspaceName: String?
    ) -> String? {
        let candidates = isInterior ? [cellName, worldspaceName] : [worldspaceName]
        return candidates.lazy.compactMap(\.self).first { !$0.isEmpty }
    }
}
