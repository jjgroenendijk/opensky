// The cube map interior water reflects when its cell names none. See
// docs/skyrim/rendering/water.md#which-cube-map.

import Foundation

nonisolated public struct WaterCubeMapSettings: Equatable, Sendable {
    /// `sDefaultCubeMap`, relative to `textures\`.
    public var defaultCubeMap = "Cubemaps\\CaveGreenCube_e.dds"

    public static let vanilla = Self()

    public init() {}

    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> Self {
        var settings = vanilla
        if let name = store.text("sDefaultCubeMap").flatMap({ text($0) }), !name.isEmpty {
            settings.defaultCubeMap = name
        }
        return settings
    }

    /// The texture path of a record's cube map: `textures\` and the name, lowercased.
    public static func texturePath(_ name: String) -> String? {
        var path = name.replacingOccurrences(of: "/", with: "\\").lowercased()
        if path.hasPrefix("data\\") {
            path.removeFirst(5)
        }
        guard !path.isEmpty else { return nil }
        return path.hasPrefix("textures\\") ? path : "textures\\" + path
    }

    /// Interior water reflects the cell's `XWEM`, else the default; exterior water the
    /// worldspace's `XWEM`, else none. The file must exist.
    public func cubeMap(
        cellMap: String?, worldspaceMap: String?, isInterior: Bool, exists: (String) -> Bool
    ) -> String? {
        let name = isInterior ? (cellMap ?? defaultCubeMap) : worldspaceMap
        guard let path = name.flatMap(Self.texturePath), exists(path) else { return nil }
        return path
    }
}
