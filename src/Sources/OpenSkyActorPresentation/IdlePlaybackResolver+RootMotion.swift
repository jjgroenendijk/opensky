// The root motion of an idle's clip, read from the project's animation data text
// files. See docs/skyrim/formats/animation-data.md.

import Foundation
import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyWorldInterface

/// One project's clip list and motion table.
nonisolated struct IdleMotionProject {
    let clips: AnimationDataProject
    let motions: AnimationMotionTable
}

nonisolated extension IdlePlaybackResolver {
    static let animationDataFolder = "meshes\\animationdata\\"

    /// The first project in the folder that knows the generator. The character folder
    /// holds two projects, `defaultfemale` and `defaultmale`.
    func rootMotion(generator: String, project folder: String) -> AnimationRootMotion? {
        for project in motionProjects(in: folder) {
            if let clip = project.clips.clip(named: generator) {
                return project.motions.motions[clip.motionIndex]
            }
        }
        return nil
    }

    /// The root travel of every clip `event` blends, each weighted, mirrored clips with x
    /// negated. The blend lasts as long as its slowest clip, and each clip's travel is read
    /// where its own speed has taken it by then
    /// (docs/skyrim/world/dragon-landing.md#approach-clips).
    func blendedTravel(
        _ event: String, behaviorFile: String, project: String, variables: [String: Float]
    ) -> IdleClipTravel? {
        let weighted = index(project: project)
            .weightedClips(forEvent: event, behaviorFile: behaviorFile, variables: variables)
            .compactMap { clip in
                rootMotion(generator: clip.generatorName, project: project).map { (clip, $0) }
            }
        return Self.blend(weighted)
    }

    static func blend(_ clips: [(BehaviorWeightedClip, AnimationRootMotion)]) -> IdleClipTravel? {
        guard !clips.isEmpty else { return nil }
        let speed = { (clip: BehaviorWeightedClip) in
            clip.playbackSpeed > 0 ? clip.playbackSpeed : 1
        }
        let seconds = clips.map { $0.1.duration / speed($0.0) }.max() ?? 0
        let travel = clips.reduce(SIMD3<Float>.zero) { sum, pair in
            let (clip, motion) = pair
            var offset = motion.offset(at: min(seconds * speed(clip), motion.duration))
            if clip.mirrored {
                offset.x = -offset.x
            }
            return sum + offset * clip.weight
        }
        var blended = IdleClipTravel(travel: travel, seconds: seconds)
        for (clip, motion) in clips {
            let single = IdleClipTravel(motion)
            blended.turn += (clip.mirrored ? -single.turn : single.turn) * clip.weight
            blended.endSpeed += single.endSpeed * speed(clip) * clip.weight
        }
        return blended
    }

    private func motionProjects(in folder: String) -> [IdleMotionProject] {
        if let known = motionProjects[folder] {
            return known
        }
        let directory = folder.hasSuffix("\\") ? String(folder.dropLast()) : folder
        let projects = files.fileNames(inDirectory: directory)
            .compactMap { path -> IdleMotionProject? in
                let name = path.split(separator: "\\").last.map { $0.lowercased() } ?? ""
                guard name.hasSuffix(".hkx") else { return nil }
                let stem = String(name.dropLast(".hkx".count))
                let clipPath = Self.animationDataFolder + stem + ".txt"
                let motionPath = Self.animationDataFolder + "boundanims\\anims_" + stem + ".txt"
                guard
                    let clipText = text(clipPath),
                    let clips = attempt({ try AnimationDataProject(text: clipText) }),
                    let motionText = text(motionPath),
                    let motions = attempt({ try AnimationMotionTable(text: motionText) })
                else { return nil }
                return IdleMotionProject(clips: clips, motions: motions)
            }
        motionProjects[folder] = projects
        return projects
    }

    private func text(_ path: String) -> String? {
        attempt { try files.contents(forPath: path) }.flatMap { String(bytes: $0, encoding: .utf8) }
    }
}
