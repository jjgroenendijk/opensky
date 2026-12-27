// `PlayGamebryoAnimation`: a script plays a named sequence of a placed mesh over its own
// controllers (docs/skyrim/scripting/papyrus-world-reads.md#playgamebryoanimation).

import Foundation
import OpenSkyFormatsCore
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
    /// Starts `name` on the reference's mesh and stops any other script-played sequence.
    /// `startOver` false goes on from where the sequence last stopped.
    public func playGamebryoSequence(
        _ name: String, on reference: UInt32, startOver: Bool, easeIn: Float
    ) -> GamebryoSequencePlay {
        guard let entry = running[reference] else { return .noController }
        guard
            let sequence = entry.mesh.rig.sequences.first(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            })
        else { return .noSequence }
        let key = sequence.name.lowercased()
        if let current = entry.scripted {
            entry.stoppedAt[current.sequence.name.lowercased()] = current.seconds
        }
        let resumed = startOver ? 0 : entry.stoppedAt[key] ?? 0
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
