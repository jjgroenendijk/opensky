// The attack travel and body size the melee range gate reads, from the install's animation
// set data and each project's clips. Files load off the main actor; until they arrive the
// travel is 0. See docs/skyrim/combat/attack-data.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface

nonisolated enum AttackTravelProjectError: Error, Equatable {
    /// The file at the path is not UTF-8 text.
    case notText(String)
}

/// One project's attack sets, clip list, and motion table.
nonisolated struct AttackTravelProject: Sendable {
    let sets: [AnimationSet]
    let clips: AnimationDataProject
    let motions: AnimationMotionTable

    static let setDataPath = "meshes\\animationsetdatasinglefile.txt"
    static let folder = "meshes\\animationdata\\"

    init(project: String, files: any GameFileSource) throws {
        let text = { (path: String) throws -> String in
            guard let text = try String(bytes: files.contents(forPath: path), encoding: .utf8)
            else { throw AttackTravelProjectError.notText(path) }
            return text
        }
        sets = try AnimationSetData(text: text(Self.setDataPath)).projects[project] ?? []
        clips = try AnimationDataProject(text: text(Self.folder + project + ".txt"))
        motions = try AnimationMotionTable(
            text: text(Self.folder + "boundanims\\anims_" + project + ".txt")
        )
    }
}

/// Each project's attack travel data, loaded once off the main actor.
@MainActor
final class AttackTravelProjects {
    private let loader: AssetLoader<String, AttackTravelProject>

    init(worker: any AssetLoadWorking<String, AttackTravelProject>) {
        loader = AssetLoader(worker: worker)
    }

    convenience init(files: any GameFileSource) {
        self.init(worker: SerialAssetLoadWorker { project in
            try AttackTravelProject(project: project, files: files)
        })
    }

    /// The project's data once loaded; nil while it loads or when it failed.
    func project(_ name: String) -> AttackTravelProject? {
        _ = loader.drain()
        return loader.value(for: name)
    }
}

/// The equipment flags each animation project uses. The first race asked for decides for every
/// race of the project; men and women have projects of their own.
nonisolated struct SharedEquipmentFlags {
    private var byProject: [String: UInt32?] = [:]

    mutating func flags(ofProject project: String, race: UInt32?) -> UInt32? {
        if let known = byProject[project] {
            return known
        }
        byProject[project] = .some(race)
        return race
    }
}

@MainActor
final class CombatAttackTravelAdapter {
    let game: any CombatWorldHost
    let impactEffects: CombatImpactEffectsAdapter
    private var projects: AttackTravelProjects?
    private var equipmentFlags = SharedEquipmentFlags()

    init(game: any CombatWorldHost, impactEffects: CombatImpactEffectsAdapter) {
        self.game = game
        self.impactEffects = impactEffects
    }

    func attackTravel(of key: ReferenceKey, right: CombatHandType, left: CombatHandType) -> Float {
        guard case let (loaded, set?)? = attackSet(of: key, right: right, left: left) else {
            return 0
        }
        return AttackTravel.travel(
            events: impactEffects.attacks(of: key).compactMap(\.event),
            set: set, clips: AttackClipData(clips: loaded.clips, motions: loaded.motions),
            scale: game.actorWorld.combatActor(key: key)?.scale ?? 1
        )
    }

    func attackClips(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> [String: AttackClipReach]? {
        guard case let (loaded, set)? = attackSet(of: key, right: right, left: left) else {
            return nil
        }
        return set.map {
            AttackTravel.clips(
                set: $0, clips: AttackClipData(clips: loaded.clips, motions: loaded.motions)
            )
        } ?? [:]
    }

    /// An entry is a candidate only when the project has clips for its event at the actor's
    /// hand types (docs/skyrim/combat/attack-data.md#attack-events-in-the-game).
    func attackEvents(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Set<String>? {
        guard case let (_, set)? = attackSet(of: key, right: right, left: left) else {
            return nil
        }
        return Set((set?.attacks ?? []).map { $0.event.lowercased() })
    }

    /// The loaded project and the attack set its hand types pick, which is nil when none
    /// matches. Nil while the project loads.
    private func attackSet(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> (AttackTravelProject, AnimationSet?)? {
        if projects == nil, let files = game.combatRecords?.scriptFileSystem {
            projects = AttackTravelProjects(files: files)
        }
        guard
            let project = project(of: key),
            let loaded = projects?.project(project)
        else { return nil }
        let flags = equipmentFlags.flags(
            ofProject: project, race: impactEffects.raceDetails(of: key)?.equipmentFlags
        )
        return (loaded, AnimationSet.attackSet(
            in: loaded.sets,
            hands: AnimationHandTypes(right: Int(right.rawValue), left: Int(left.rawValue)),
            equipmentFlags: flags
        ))
    }

    /// Half the width and half the depth of the actor base's `OBND`.
    func flatHalfSize(of key: ReferenceKey) -> SIMD2<Float>? {
        guard
            let base = base(of: key),
            let bounds = game.combatRecords?.actorValueBaselines?.resolver?.templates
                .actors[base.rawValue]?.details.bounds
        else { return nil }
        return AttackTravel.flatHalfSize(of: bounds)
    }

    /// `defaultmale` from the race's behaviour graph for the actor's sex.
    private func project(of key: ReferenceKey) -> String? {
        guard
            let base = base(of: key),
            let resolver = game.combatRecords?.actorValueBaselines?.resolver,
            let graphs = impactEffects.raceDetails(of: key)?.behaviorGraphs
        else { return nil }
        let female = ActorIdentityRecords(resolver: resolver).isFemale(ofBase: base) ?? false
        guard let path = (female ? graphs.female : graphs.male)?.path ?? graphs.male?.path
        else { return nil }
        return AttackTravel.projectName(graphPath: path)
    }

    private func base(of key: ReferenceKey) -> FormID? {
        switch game.actorWorld.actorValueHolder(for: key)?.subject {
        case let .actor(base)?: base
        case .player?: MenuRecordData.playerBase
        default: nil
        }
    }
}
