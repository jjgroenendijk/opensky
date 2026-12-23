// Runs `RegionSoundScheduler` commands on the engine. A loop has no position; a one-shot plays
// at a place around the listener. See docs/skyrim/audio/world-sfx.md#region-sounds.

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

    /// Checks the region sounds: starts at most one, and fades the loops that may not play.
    public func tickAmbience(deltaTime: Float) {
        guard ambienceEnabled, engine.isRunning else { return }
        let mayPlay = regionSoundGate()
        RegionCommands(owner: self).run(regionSounds.advance(
            deltaTime: deltaTime,
            mayPlay: mayPlay
        ))
    }

    /// Hands the wanted bed to the scheduler, whose next check follows it.
    func applyDesiredBed() {
        regionSounds.replace(desiredBed.entries.compactMap(regionSound))
    }

    private func regionSound(_ entry: AmbienceBed.Entry) -> RegionSound? {
        guard let descriptor = attempt({ try soundStore?.resolveAny(entry.sound).descriptor })
        else {
            return nil
        }
        return RegionSound(entry: entry, conditions: descriptor.conditions)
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
        let place = loops ? nil : regionSounds.place(around: engine.listenerWorldPosition)
        playback
            .playResolved(
                id: sound,
                at: place,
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

    /// Stops every ambience sound at once, as turning ambience off does.
    func retireAmbience() {
        ambienceGeneration += 1
        regionSounds.stopAll()
        for sourceID in Array(ambienceLoopSources.values) + ambienceOneShotSources {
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
    /// Fades and starts the region sounds the scheduler asked for.
    struct RegionCommands {
        unowned let owner: WorldAudioSoundDirector

        func run(_ commands: RegionSoundCommands) {
            for sound in commands.fadeLoops {
                if let sourceID = owner.ambienceLoopSources.removeValue(forKey: sound) {
                    owner.engine.fadeOutAndStopSource(
                        id: sourceID,
                        overSeconds: commands.fadeSeconds
                    )
                }
            }
            if let sound = commands.startLoop {
                owner.startRegionSound(sound, loops: true)
            }
            if let sound = commands.oneShot {
                owner.startRegionSound(sound, loops: false)
            }
        }
    }
}
