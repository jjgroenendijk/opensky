// How each plugin's own master list changes the active list: an inactive master joins,
// master files load first, a master file's masters move ahead of it, and a missing
// master stops the load. Pure: the header facts come in. See docs/skyrim/formats/plugins-txt.md.

import Foundation

nonisolated public enum PluginMasterOrder: Sendable {
    /// What the order needs from one plugin's `TES4` record.
    public struct HeaderFacts: Equatable, Sendable {
        /// Header flag `0x1`, or the `.esm` or `.esl` extension.
        public let isMaster: Bool
        /// The `HEDR` version.
        public let version: Float
        public let masters: [String]

        public init(isMaster: Bool, version: Float, masters: [String]) {
            self.isMaster = isMaster
            self.version = version
            self.masters = masters
        }
    }

    /// The newest `HEDR` version the game loads.
    public static let newestVersion: Float = 1.71

    public struct Result: Equatable, Sendable {
        /// The plugins to load, lowest priority first, as indices into the candidates.
        public let order: [Int]
        /// The candidates added only because an active plugin names them as a master.
        public let addedMasters: Set<Int>
        public let failures: [PluginMasterFailure]
    }

    /// Arranges `active`, indices into `candidates` in list order. `candidates` holds every
    /// plugin in `Data`; `index(of:)` finds one by a `MAST` name, without case.
    public static func arrange(
        active: [Int],
        candidates: [(name: String, facts: HeaderFacts)],
        index: (String) -> Int?
    ) -> Result {
        var listed: [Int] = []
        var added: Set<Int> = []
        var failures: [PluginMasterFailure] = []
        var checked: Set<Int> = []

        func check(_ plugin: Int) {
            guard checked.insert(plugin).inserted else { return }
            for master in candidates[plugin].facts.masters {
                guard let found = index(master) else {
                    failures.append(PluginMasterFailure(
                        plugin: candidates[plugin].name, master: master, reason: .missing
                    ))
                    continue
                }
                let version = candidates[found].facts.version
                if version > newestVersion {
                    failures.append(PluginMasterFailure(
                        plugin: candidates[plugin].name, master: master, reason: .tooNew(version)
                    ))
                    continue
                }
                if !listed.contains(found), !active.contains(found) {
                    listed.append(found)
                    added.insert(found)
                }
                check(found)
            }
        }

        for plugin in active where candidates[plugin].facts.version <= newestVersion {
            if !listed.contains(plugin) {
                listed.append(plugin)
            }
            check(plugin)
        }
        let masters = listed.filter { candidates[$0].facts.isMaster }
        let others = listed.filter { !candidates[$0].facts.isMaster }
        return Result(
            order: mastersAhead(masters, candidates: candidates, index: index) + others,
            addedMasters: added,
            failures: failures
        )
    }

    /// Moves the masters a master file needs ahead of it, keeping the rest in order.
    private static func mastersAhead(
        _ files: [Int],
        candidates: [(name: String, facts: HeaderFacts)],
        index: (String) -> Int?
    ) -> [Int] {
        var placed: [Int] = []
        func place(_ file: Int, visiting: Set<Int>) {
            guard !placed.contains(file), !visiting.contains(file) else { return }
            for master in candidates[file].facts.masters {
                if let found = index(master), files.contains(found) {
                    place(found, visiting: visiting.union([file]))
                }
            }
            placed.append(file)
        }
        for file in files {
            place(file, visiting: [])
        }
        return placed
    }
}

/// Why a plugin's master stops the load.
nonisolated public struct PluginMasterFailure:
    Error, Equatable, Sendable, CustomStringConvertible
{
    public enum Reason: Equatable, Sendable {
        case missing
        /// The master's `HEDR` version is above the newest the game reads.
        case tooNew(Float)
    }

    public let plugin: String
    public let master: String
    public let reason: Reason

    public var description: String {
        switch reason {
        case .missing:
            "\(plugin) needs the master \(master), which is not in Data"
        case let .tooNew(version):
            "\(plugin) needs the master \(master), whose version \(version) is above "
                + "\(PluginMasterOrder.newestVersion)"
        }
    }
}
