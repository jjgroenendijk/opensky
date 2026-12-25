// The point lights of a scene. A light on an animated node moves; the others never change.

import OpenSkyRenderCore
import Synchronization

nonisolated struct SceneLights: Sendable {
    private let still: [RenderPointLight]
    /// Nil for a scene in which no light moves.
    private let moving: MovingSceneLights?

    init(_ lights: [RenderPointLight]) {
        still = lights
        moving = MovingSceneLights(lights)
    }

    var current: [RenderPointLight] {
        moving?.current ?? still
    }

    /// Puts the lights on animated nodes where their nodes are now. True when one moved.
    func followNodes() -> Bool {
        moving?.followNodes() ?? false
    }
}

/// Advanced on the main actor after the build queue hands the scene over.
nonisolated private final class MovingSceneLights: Sendable {
    private let indices: [Int]
    private let lights: Mutex<[RenderPointLight]>

    init?(_ lights: [RenderPointLight]) {
        let indices = lights.indices.filter { lights[$0].mount != nil }
        guard !indices.isEmpty else { return nil }
        self.indices = indices
        self.lights = Mutex(lights.map(\.onNode))
    }

    var current: [RenderPointLight] {
        lights.withLock { $0 }
    }

    func followNodes() -> Bool {
        lights.withLock { lights in
            var moved = false
            for index in indices {
                let light = lights[index].onNode
                guard light != lights[index] else { continue }
                lights[index] = light
                moved = true
            }
            return moved
        }
    }
}
