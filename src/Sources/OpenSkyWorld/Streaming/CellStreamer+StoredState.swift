// Values the streamer keeps between frames.

import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension CellStreamer {
    /// The cells whose scripts wait to attach, oldest first.
    struct AttachmentQueue {
        var cells: [CellAttachment] = []
    }

    /// Where each actor of the interior stands; nil outside an interior.
    struct InteriorPlacements {
        let byKey: [ReferenceKey: ResidentActorPlacement]?

        init(scene: CellScene?) {
            byKey = scene.map {
                ResidentActorPlacement.index([(location: $0.location, references: $0.references)])
            }
        }
    }
}
