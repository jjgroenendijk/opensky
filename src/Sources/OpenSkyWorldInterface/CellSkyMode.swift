// What the sky draws for the player's cell, and where its light comes from
// (docs/skyrim/sky/modes.md).

public import OpenSkyFormatsESM

nonisolated public enum CellSkyMode: String, Equatable, Sendable {
    /// No sky, no weather; the cell's own light.
    case none
    /// The sky, clouds, stars, and moons, lit by the cell or the worldspace's template; no sun.
    case dome
    /// The full outdoor weather, with the sun, its light, and its precipitation.
    case full

    /// A worldspace's part in the mode: its lighting template and its "no sky" flag.
    public struct WorldSky: Equatable, Sendable {
        public var hasLightingTemplate: Bool
        public var hidesSky: Bool

        public init(hasLightingTemplate: Bool = false, hidesSky: Bool = false) {
            self.hasLightingTemplate = hasLightingTemplate
            self.hidesSky = hidesSky
        }

        public init(of world: Worldspace) {
            self.init(
                hasLightingTemplate: world.details.interiorLighting != nil,
                hidesSky: world.flags.contains(.noSky)
            )
        }
    }

    /// "Show sky" draws the dome, and "use sky lighting" as well the full sky, unless the
    /// worldspace the player was last outdoors in has a lighting template.
    public static func interior(
        _ flags: Cell.Flags,
        in world: WorldSky = WorldSky()
    ) -> CellSkyMode {
        guard flags.contains(.showSky) else { return .none }
        guard flags.contains(.useSkyLighting) else { return .dome }
        return exterior(in: world)
    }

    /// A worldspace with a lighting template draws the dome, or no sky with its own flag.
    public static func exterior(in world: WorldSky) -> CellSkyMode {
        guard world.hasLightingTemplate else { return .full }
        return world.hidesSky ? .none : .dome
    }
}
