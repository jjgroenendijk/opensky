// Three objects per prepared effect model (docs/skyrim/physics/impulses.md#shared-splash-models).

import Foundation

nonisolated public struct SharedModelLimit: Equatable, Sendable {
    /// The objects of one model.
    public static let objects = 3
    private let models: Set<String>

    public init(paths: [String] = []) {
        models = Set(paths.filter { !$0.isEmpty }.map(Self.key(of:)))
    }

    func covers(_ path: String?) -> Bool {
        !models.isEmpty && path.map { models.contains(Self.key(of: $0)) } == true
    }

    /// The path from `meshes\` on, without case or the kind of slash.
    static func key(of path: String) -> String {
        let plain = path.lowercased().replacingOccurrences(of: "/", with: "\\")
        guard let folder = plain.range(of: "meshes\\") else { return plain }
        return String(plain[folder.upperBound...])
    }
}
