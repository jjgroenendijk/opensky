// Runs `RegionSoundScheduler` commands on the engine. Region sounds have no position,
// so they play non-positional. See docs/skyrim/audio/world-sfx.md#region-sounds.

import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM

extension WorldAudioSoundDirector {
    /// The bed the readout shows. Reports "none" unless one of this director's
    /// region sources is still alive in the engine.
    public var currentAmbienceDescription: String {
        pruneRetiredAmbienceSources()
        guard !ambienceLoopSources.isEmpty || !ambienceOneShotSources.isEmpty else {
            return "none"
        }
        return desiredBed.entries
            .map(\.sound.description)
            .joined(separator: ", ")
    }

    /// Rolls the region one-shots and follows weather and condition changes.
    public func tickAmbience(deltaTime: Float) {
        guard ambienceEnabled, engine.isRunning else { return }
        let mayPlay = regionSoundGate()
        RegionCommands(owner: self).run(regionSounds.advance(
            deltaTime: deltaTime,
            mayPlay: mayPlay
        ))
    }

    /// Single path from wanted state to playing state, shared by the context
    /// change and the control toggle so the two cannot drift apart. The old loops fade
    /// out over `fadeOut` seconds; 0 stops them at once.
    func applyAmbienceState(fadeOut: Float = 0) {
        retireAmbience(fadeOut: fadeOut)
        guard ambienceEnabled, engine.isRunning else { return }
        let sounds = desiredBed.entries.compactMap(regionSound)
        RegionCommands(owner: self).run(regionSounds.replace(sounds, mayPlay: regionSoundGate()))
    }

    private func regionSound(_ entry: AmbienceBed.Entry) -> RegionSound? {
        guard let descriptor = attempt({ try soundStore?.resolveAny(entry.sound).descriptor })
        else {
            return nil
        }
        return RegionSound(
            entry: entry, loops: descriptor.playsAsLoop, conditions: descriptor.conditions
        )
    }

    /// The weather is read once per decision, not once per sound.
    private func regionSoundGate() -> (RegionSound) -> Bool {
        let weather = regionGates.currentWeather()
        let conditionsPass = regionGates.soundConditionsPass
        return { $0.entry.plays(in: weather) && conditionsPass($0.conditions) }
    }

    /// A loop whose file arrives after the scheduler stopped it does not start.
    func startRegionSound(_ sound: FormID, loops: Bool) {
        let generation = ambienceGeneration
        playback
            .playResolved(
                id: sound,
                at: nil,
                kind: "ambience",
                loops: loops
            ) { [weak self] source in
                guard let self, generation == ambienceGeneration, ambienceEnabled else {
                    return false
                }
                guard loops else {
                    ambienceOneShotSources.append(source)
                    return true
                }
                guard regionSounds.playingLoops.contains(sound), ambienceLoopSources[sound] == nil
                else { return false }
                ambienceLoopSources[sound] = source
                engine.fadeSource(id: source, to: 0, overSeconds: 0)
                engine.fadeSource(id: source, to: 1, overSeconds: ambienceLoopFadeIn)
                return true
            }
    }

    private func retireAmbience(fadeOut: Float) {
        ambienceGeneration += 1
        _ = regionSounds.stopAll()
        for sourceID in ambienceLoopSources.values {
            engine.fadeOutAndStopSource(id: sourceID, overSeconds: fadeOut)
        }
        for sourceID in ambienceOneShotSources {
            engine.stopSource(id: sourceID)
        }
        ambienceLoopSources.removeAll()
        ambienceOneShotSources.removeAll()
    }

    /// Forgets ids the engine already stopped on its own, so the tracked sets
    /// only ever name sources that are actually playing.
    private func pruneRetiredAmbienceSources() {
        let live = Set(engine.sources.map(\.id))
        ambienceLoopSources = ambienceLoopSources.filter { live.contains($0.value) }
        ambienceOneShotSources.removeAll { !live.contains($0) }
    }
}

extension WorldAudioSoundDirector {
    /// Stops, fades, and starts the region sounds the scheduler asked for.
    struct RegionCommands {
        unowned let owner: WorldAudioSoundDirector

        func run(_ commands: RegionSoundCommands) {
            for sound in commands.stopLoops {
                if let sourceID = owner.ambienceLoopSources.removeValue(forKey: sound) {
                    owner.engine.stopSource(id: sourceID)
                }
            }
            for sound in commands.fadeLoops {
                if let sourceID = owner.ambienceLoopSources.removeValue(forKey: sound) {
                    owner.engine.fadeOutAndStopSource(
                        id: sourceID,
                        overSeconds: commands.fadeSeconds
                    )
                }
            }
            for sound in commands.startLoops {
                owner.startRegionSound(sound, loops: true)
            }
            if let sound = commands.oneShot {
                owner.startRegionSound(sound, loops: false)
            }
        }
    }
}
