// `PlayGamebryoAnimation`: a script plays a named sequence of a placed mesh over its own
// controllers (docs/skyrim/scripting/papyrus-world-reads.md#playgamebryoanimation).

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
import OpenSkyRendering
import OpenSkyRenderResources
public import OpenSkyWorldInterface

/// One sequence a script started, with its clock and its blend-in time.
nonisolated struct ScriptedSequence: Sendable {
    let sequence: NIFSequence
    var seconds: Float
    var easeIn: Float
    var easedSeconds: Float = 0

    /// The weight after the ease-in: it rises in a line from 0 to 1.
    var weight: Float {
        easeIn > 0 ? min(easedSeconds / easeIn, 1) : 1
    }
}

extension NodeControllerCoordinator {
    /// The game keeps no sequence of these names.
    private static let idleNames: Set = ["idle", "specialidle"]

    /// The sequence that plays on each reference, and those of the meshes that are unloaded.
    public func savedSequences() -> [ReferenceKey: SavedObjectSequence] {
        running.values.reduce(into: storedSequences) { saved, entry in
            guard let key = entry.key else { return }
            saved[key] = Self.saved(entry)
        }
    }

    /// Stops every script-played sequence and goes on with those of a save.
    public func restoreSequences(_ saved: [ReferenceKey: SavedObjectSequence]) {
        storedSequences = saved
        for entry in running.values {
            entry.scripted = nil
            entry.startedAt = [:]
            resumeStored(entry)
        }
    }

    /// Keeps the sequence of a mesh that unloads. No time passes for it.
    func store(_ entry: Running) {
        guard let key = entry.key, let saved = Self.saved(entry) else { return }
        storedSequences[key] = saved
    }

    /// An ease-in that still ran counts as finished. A name the mesh lacks is skipped.
    func resumeStored(_ entry: Running) {
        guard
            let key = entry.key, let saved = storedSequences.removeValue(forKey: key),
            let sequence = Self.sequence(named: saved.name, of: entry)
        else { return }
        entry.scripted = ScriptedSequence(sequence: sequence, seconds: saved.seconds, easeIn: 0)
    }

    private static func saved(_ entry: Running) -> SavedObjectSequence? {
        guard
            let scripted = entry.scripted,
            !idleNames.contains(scripted.sequence.name.lowercased())
        else { return nil }
        return SavedObjectSequence(name: scripted.sequence.name, seconds: scripted.seconds)
    }

    private static func sequence(named name: String, of entry: Running) -> NIFSequence? {
        entry.mesh.rig.sequences.first {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// Starts `name` on the reference's mesh and stops any other script-played sequence.
    /// `startOver` false goes on as if the sequence had never stopped.
    public func playGamebryoSequence(
        _ name: String, on reference: UInt32, startOver: Bool, easeIn: Float
    ) -> GamebryoSequencePlay {
        guard let entry = running[reference] else { return .noController }
        guard let sequence = Self.sequence(named: name, of: entry) else { return .noSequence }
        let key = sequence.name.lowercased()
        if let current = entry.scripted {
            entry.startedAt[current.sequence.name.lowercased()] = clock - current.seconds
        }
        let resumed = startOver ? 0 : entry.startedAt[key].map { clock - $0 } ?? 0
        entry.scripted = ScriptedSequence(sequence: sequence, seconds: resumed, easeIn: easeIn)
        return .played
    }

    /// The sequence a script plays on the reference, for the agent's state read.
    func scriptedSequence(of reference: UInt32) -> String? {
        running[reference]?.scripted?.sequence.name
    }

    func playScripted(_ entry: Running, deltaTime: Float) {
        guard var scripted = entry.scripted else { return }
        let passed = scripted.sequence.textKeys(
            passedFrom: scripted.seconds, to: scripted.seconds + deltaTime
        )
        for key in passed {
            world?.nodeSequencePassed(textKey: key, reference: entry.mesh.reference)
        }
        scripted.seconds += deltaTime
        scripted.easedSeconds += deltaTime
        entry.animator.play(scripted.sequence, after: scripted.seconds, weight: scripted.weight)
        entry.scripted = scripted
        let name = scripted.sequence.name
        entry.mesh.materials?.play([
            RunningSequence(name: name, seconds: scripted.seconds, weight: scripted.weight)
        ])
        let played = [PlayedSequence(name: name, weight: scripted.weight)]
        entry.mesh.particles.forEach { $0.play(played) }
    }
}
