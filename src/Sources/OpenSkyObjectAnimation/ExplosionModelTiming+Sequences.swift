// Reads the hit time and the end of an explosion model's area effect sequence.

import Foundation
import OpenSkyFormatsMesh
import OpenSkyWorldInterface

nonisolated extension ExplosionModelTiming {
    static let sequenceName = "SpecialIdle_AreaEffect"
    static let hitPrefix = "hit"

    /// The first text key that starts with `Hit`, in any case, gives the hit time.
    init(sequences: [NIFSequence]) {
        let sequence = sequences.first {
            $0.name.caseInsensitiveCompare(Self.sequenceName) == .orderedSame
        }
        let hit = sequence?.textKeys.first { $0.value.lowercased().hasPrefix(Self.hitPrefix) }
        self.init(hitSeconds: hit?.time ?? 0, sequenceEnd: sequence?.timing.stopTime ?? 0)
    }
}
