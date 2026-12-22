// What decides the location a built cell belongs to (docs/skyrim/formats/locations.md#cell-link).

public import OpenSkyFormatsESM

nonisolated public struct CellLocationKey: Hashable, Sendable {
    public let location: CellSceneLocation?
    /// The cell's `XLCN` link, in its owner plugin's FormID space.
    public let locationLink: FormID?
    /// The cell's `XEZN`, else the worldspace's, in the owner plugin's FormID space.
    public let encounterZone: FormID?
    public let ownerPluginName: String?
    public let worldspace: FormID?

    public init(
        location: CellSceneLocation?,
        locationLink: FormID?,
        encounterZone: FormID? = nil,
        ownerPluginName: String?,
        worldspace: FormID?
    ) {
        self.location = location
        self.locationLink = locationLink
        self.encounterZone = encounterZone
        self.ownerPluginName = ownerPluginName
        self.worldspace = worldspace
    }
}
