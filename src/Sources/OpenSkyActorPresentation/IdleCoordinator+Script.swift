// Papyrus `PlayIdle`: the cases that refuse an idle at once, and what the call returns.
// See docs/skyrim/animation/idle-runtime.md#papyrus-playidle.

import Foundation
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// `PlayIdle` and `PlayIdleWithTarget`: nil when the call returns true. The idle's
    /// own conditions count. A refused call changes nothing.
    public func playScriptedIdle(
        _ idle: ResolvedFormID, on actor: ReferenceKey, target: ReferenceKey?,
        isKnockedDown: Bool
    ) -> ScriptedIdleRefusal? {
        guard let store, let record = store.idles.record(idle) else { return .conditions }
        let presence = world?.idleActors().first { $0.key == actor }
        let facts = ScriptedIdleActor(
            isLoaded: presence != nil, sitState: furnitureUses[actor]?.sitState ?? .notSitting,
            isDead: presence?.isDead ?? false, isKnockedDown: isKnockedDown,
            projectFolder: skeletonProject(of: actor)
        )
        let idleFolder = store.inheritingBehaviorFile(record).record.fileName.map {
            Self.trimmedMeshes(IdlePlaybackResolver.projectFolder(of: $0))
        }
        if let refusal = ScriptedIdleRules.refusal(facts, idleFolder: idleFolder) {
            return forcingIdleStop(refusal, on: actor)
        }
        lastStartRaised = false
        let report = fireIdle(idle, on: actor, target: target, ignoringConditions: false)
        let took = report?.source == Self.pairedSource
            ? (report?.seconds ?? 0) > 0 : lastStartRaised
        return ScriptedIdleRules.result(report, tookEvent: took).map {
            forcingIdleStop($0, on: actor)
        }
    }

    /// A refused idle stops the current one when the graph's `bForceIdleStop` is true.
    func forcingIdleStop(
        _ refusal: ScriptedIdleRefusal, on actor: ReferenceKey
    ) -> ScriptedIdleRefusal {
        if world?.idleGraphFlag(ScriptedIdleRules.forceIdleStopVariable, on: actor) == true {
            endIdle(of: actor)
            sessions[actor] = nil
        }
        return refusal
    }

    /// The project folder above `character assets` of the actor's skeleton.
    private func skeletonProject(of actor: ReferenceKey) -> String? {
        let path = actorPlayback(actor)?.clip.skeletonMeshPath
            ?? (actor == .player ? Self.playerSkeletonPath : nil)
        guard
            let lower = path?.lowercased().replacingOccurrences(of: "/", with: "\\"),
            let range = lower.range(of: "character assets\\", options: .backwards)
        else { return nil }
        return Self.trimmedMeshes(String(lower[..<range.lowerBound]))
    }

    private static func trimmedMeshes(_ folder: String) -> String {
        folder.hasPrefix("meshes\\") ? String(folder.dropFirst("meshes\\".count)) : folder
    }
}
