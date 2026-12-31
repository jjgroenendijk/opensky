// The clip sets of one behaviour project, and which set an event asks for
// (docs/skyrim/animation/clip-loading.md#how-a-set-is-found).

import Foundation
public import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData
import Synchronization

nonisolated public struct ProjectClipSets: Sendable {
    /// The events that ask for a weapon set, one of which the draw action sends. No pair of hands
    /// passes for both in the vanilla file, so the order does not matter.
    static let weaponEvents = ["WeapEquip", "Magic_Equip"]

    public let sets: [AnimationSet]
    /// The file names of each set's clips, of those the character lists.
    private let clipNames: [[String]]
    private let indicesByEvent: [String: [Int]]
    /// The variables other than the hand types that pick a weapon set, such as
    /// `iWantMountedWeaponAnims`.
    let weaponVariables: [String]

    public init(sets: [AnimationSet], clipPaths: [String]) {
        let names = Dictionary(
            clipPaths.map { (AnimationSetFile(path: $0), InstallBehaviorClipSource.key($0)) },
            uniquingKeysWith: { _, last in last }
        )
        self.sets = sets
        clipNames = sets.map { $0.files.compactMap { names[$0] } }
        var byEvent: [String: [Int]] = [:]
        for (index, set) in sets.enumerated() {
            for event in set.triggers.isEmpty ? [""] : Set(set.triggers.map { $0.lowercased() }) {
                byEvent[event, default: []].append(index)
            }
        }
        indicesByEvent = byEvent
        let picksWeapon = Self.weaponEvents.flatMap { byEvent[$0.lowercased()] ?? [] }
        weaponVariables = Set(picksWeapon.flatMap { sets[$0].conditions.map(\.variable) })
            .subtracting([AnimationHandTypes.rightVariable, AnimationHandTypes.leftVariable])
            .sorted()
    }

    /// The first set that lists `event` and whose conditions hold; the base set for an empty
    /// event. `hands` come before the graph's own hand types.
    func set(
        for event: String, hands: AnimationHandTypes? = nil, variable: (String) -> Int?
    ) -> Int? {
        indicesByEvent[event.lowercased()]?.first { index in
            sets[index].passes { hands?.value(of: $0) ?? variable($0) }
        }
    }

    func weaponSet(for hands: AnimationHandTypes, variable: (String) -> Int?) -> Int? {
        for event in Self.weaponEvents {
            if let index = set(for: event, hands: hands, variable: variable) {
                return index
            }
        }
        return nil
    }

    func hold(
        _ index: Int, from source: any BehaviorClipSource, priority: AssetLoadPriority
    ) -> BehaviorClipSet {
        BehaviorClipSet(clipNames[index].map {
            source.hold(named: $0, bindingIndex: -1, priority: priority)
        })
    }
}

/// The order in which the sets of all actors load
/// (docs/skyrim/animation/clip-loading.md#when-an-actor-holds-them).
nonisolated enum ClipSetRank: Int {
    case instantFurniture
    case playerWeapon
    case actorWeapon
    case playerIdle
    case actorIdle
    /// Behind a loaded save, where nothing waits for it.
    case base

    var priority: AssetLoadPriority {
        .ahead(rank: rawValue)
    }
}

/// The set file of an install, parsed once for all its projects.
nonisolated public final class ClipSetLibrary: Sendable {
    public static let path = "meshes\\animationsetdatasinglefile.txt"

    private let files: any GameFileSource
    private let parsed = Mutex<AnimationSetData??>(nil)

    public init(files: any GameFileSource) {
        self.files = files
    }

    /// The sets of the project at `projectPath`, such as
    /// `meshes\actors\wolf\wolfproject.hkx`; nil when the file does not name it.
    public func sets(ofProject projectPath: String, clipPaths: [String]) -> ProjectClipSets? {
        let data = parsed.withLock { parsed in
            if let parsed {
                return parsed
            }
            let data = attempt {
                try AnimationSetData(text: String(
                    bytes: files.contents(forPath: Self.path), encoding: .isoLatin1
                ) ?? "")
            }
            parsed = data
            return data
        }
        return data?.projects[SpeedSampleTable.key(forFile: projectPath)].map {
            ProjectClipSets(sets: $0, clipPaths: clipPaths)
        }
    }
}
