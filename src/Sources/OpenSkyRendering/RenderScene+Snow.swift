// Whether a scene draws snow, so a frame without snow skips the snow subsurface pass.

import OpenSkyRenderResources

nonisolated extension RenderScene {
    /// Snow land, a snow mesh, or a mesh under a snow directional material.
    public var drawsSnow: Bool {
        for item in terrain where item.snowLayers != 0 {
            return true
        }
        for list in [opaque, alphaTested] {
            for group in list where group.material.surface.drawsSnow {
                return true
            }
        }
        return false
    }
}

nonisolated extension RenderSurfaceMaterial {
    var drawsSnow: Bool {
        isSnow || isSnowBase || projected?.isSnow == true
    }
}
