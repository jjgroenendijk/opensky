// What the `state objects` read shows of a placed object's particle systems.

import OpenSkyRendering
import OpenSkyWorldInterface

nonisolated extension ObjectParticleRow {
    init(_ playback: ParticlePlayback) {
        self.init(
            system: playback.name, count: playback.liveCount, opacity: playback.shownOpacity,
            centre: playback.liveCentre
        )
    }
}
