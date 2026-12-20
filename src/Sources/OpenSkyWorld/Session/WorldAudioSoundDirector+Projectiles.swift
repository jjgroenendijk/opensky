// The sound each projectile plays in flight, its `PROJ` `DATA` sound. It follows the
// projectile; one the player did not fire plays at the nearest point of each frame's flight
// line for a fly-by, and starts again there when it had ended. See
// docs/skyrim/formats/projectiles.md.

public import OpenSkyAudio
public import OpenSkyFormatsESM
import simd

/// One projectile's flight sound and what the next frame needs to move it.
public struct ProjectileSoundPlay: Equatable, Sendable {
    public let sound: FormID
    public let isArrow: Bool
    /// The source, once its file has loaded.
    public internal(set) var sourceID: Int?
    /// The projectile's position at the last update, where this frame's flight starts.
    public internal(set) var previous: SIMD3<Float>
    let range: ProjectileFlyByRange
    let token: Int
}

extension WorldAudioSoundDirector {
    /// Brings the flight sounds in line with the projectiles in the air: a new one starts,
    /// one still flying moves, and one that ended stops or plays out.
    public func updateProjectileSounds(
        _ sources: [ProjectileSoundSource], listener: SIMD3<Float>
    ) {
        let enabled = sfxEnabled && engine.isRunning
        var wanted: [Int: ProjectileSoundSource] = [:]
        if enabled {
            for source in sources where wanted[source.id] == nil {
                wanted[source.id] = source
            }
        }
        for (id, play) in projectileSounds where wanted[id]?.sound != play.sound {
            endProjectileSound(id)
        }
        for source in wanted.values.sorted(by: { $0.id < $1.id }) {
            if let play = projectileSounds[source.id] {
                moveProjectileSound(play, to: source, listener: listener)
            } else {
                startProjectileSound(source)
            }
        }
    }

    private func moveProjectileSound(
        _ play: ProjectileSoundPlay, to source: ProjectileSoundSource, listener: SIMD3<Float>
    ) {
        let flyBy = ProjectileFlyBy.position(
            of: source, previous: play.previous, listener: listener, range: play.range
        )
        projectileSounds[source.id]?.previous = source.position
        guard let sourceID = play.sourceID else { return }
        guard engine.sources.contains(where: { $0.id == sourceID }) else {
            if let flyBy {
                startProjectileSound(source, at: flyBy)
            }
            return
        }
        engine.moveSource(id: sourceID, to: flyBy ?? source.position)
    }

    private func startProjectileSound(
        _ source: ProjectileSoundSource,
        at point: SIMD3<Float>? = nil
    ) {
        guard let descriptor = soundStore?.descriptor(source.sound) else {
            lastSFXError = "no SNDR \(source.sound)"
            return
        }
        nextLoopToken += 1
        let token = nextLoopToken
        projectileSounds[source.id] = ProjectileSoundPlay(
            sound: source.sound, isArrow: source.isArrow, sourceID: nil,
            previous: source.position,
            range: ProjectileFlyByRange(
                outputModel: descriptor.outputModel.flatMap { outputModels?($0) }
            ),
            token: token
        )
        playback.playResolved(
            id: descriptor.formID, at: point ?? source.position, kind: "projectile sound",
            loops: descriptor.playsAsLoop
        ) { [weak self] sourceID in
            guard let self, projectileSounds[source.id]?.token == token else { return false }
            projectileSounds[source.id]?.sourceID = sourceID
            return true
        }
    }

    /// An arrow's sound stops when it hits; any other projectile lets its sound play out.
    private func endProjectileSound(_ id: Int) {
        guard
            let play = projectileSounds.removeValue(forKey: id),
            let sourceID = play.sourceID
        else { return }
        if play.isArrow {
            engine.stopSource(id: sourceID)
        } else {
            engine.releaseSource(id: sourceID)
        }
    }
}
