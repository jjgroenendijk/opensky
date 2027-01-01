// Which markers the compass shows, with their size and alpha, and where a floating quest
// marker shows (docs/skyrim/ui/compass-markers.md). Pure.

import OpenSkyFormatsCore
import OpenSkyFormatsSWF
import OpenSkyMenusInterface
import simd

nonisolated enum CompassRules {
    static let maximumQuestTargets = 16
    static let maximumLocations = 15
    static let maximumEnemies = 16
    static let maximumMarkers = 48

    /// The percentages of a marker at the player and at the fade distance.
    struct Look {
        let scale: (near: Float, far: Float)
        let alpha: (near: Float, far: Float)

        static let quest = Look(scale: (150, 100), alpha: (100, 90))
        static let other = Look(scale: (130, 90), alpha: (100, 40))
    }

    static func markers(
        in frame: CompassFrame, locations: [CompassLocation], playerSet: SIMD3<Float>?
    ) -> [HUDCompassMarker] {
        let quests = frame.quests.prefix(maximumQuestTargets).compactMap { quest in
            marker(quest.isDoor ? .questDoor : .quest, at: quest.position, look: .quest, in: frame)
        }
        let places = shownLocations(locations, in: frame).compactMap { place in
            marker(
                place.isTravelTarget
                    ? .location(icon: place.iconType) : .undiscovered(icon: place.iconType),
                at: place.position, look: .other, in: frame
            )
        }
        let enemies = frame.enemies.prefix(maximumEnemies).compactMap {
            marker(.enemy, at: $0, look: .other, in: frame)
        }
        let own = playerSet.flatMap { marker(.playerSet, at: $0, look: .other, in: frame) }
        let all = quests + places + enemies + (own.map { [$0] } ?? [])
        return Array(all.prefix(maximumMarkers))
    }

    private static func shownLocations(
        _ locations: [CompassLocation], in frame: CompassFrame
    ) -> [CompassLocation] {
        let near = locations.map { (place: $0, distance: simd_distance($0.position, frame.player)) }
            .filter { $0.distance <= frame.locationReach }
            .sorted { $0.distance < $1.distance }
        return near.prefix(maximumLocations).map(\.place)
    }

    /// Nil when the point is straight above or below the player.
    private static func marker(
        _ kind: HUDCompassMarkerKind, at point: SIMD3<Float>, look: Look, in frame: CompassFrame
    ) -> HUDCompassMarker? {
        let offset = point - frame.player
        guard simd_length_squared(SIMD2(offset.x, offset.y)) > 0.0001 else { return nil }
        let distance = simd_length(offset)
        return HUDCompassMarker(
            headingDegrees: HUDCore.headingDegrees(atan2(offset.y, offset.x)),
            opacityPercent: faded(look.alpha, distance: distance, over: frame.fadeDistance),
            kind: kind,
            scalePercent: faded(look.scale, distance: distance, over: frame.fadeDistance)
        )
    }

    static func faded(
        _ value: (near: Float, far: Float), distance: Float, over fade: Float
    ) -> Float {
        let share = fade > 0 ? min(distance, fade) / fade : 1
        return value.far + (value.near - value.far) * (1 - share * share)
    }
}

nonisolated enum FloatingMarkerRules {
    /// A marker as far as this does not show.
    static let reach: Float = 2000
    /// Up to this distance a marker has its full alpha.
    static let fullAlphaDistance: Float = 1000

    /// The view the markers are projected with, and the movie they are drawn in.
    struct View {
        let viewProjection: float4x4
        /// The width of the view over its height.
        let aspect: Float
        let frameSize: SWFRect
        let movieScale: Float
    }

    /// One entry for each quest target of the compass, nil where none shows.
    static func markers(in frame: CompassFrame, view: View) -> [HUDFloatingMarker?] {
        frame.quests.prefix(CompassRules.maximumQuestTargets).map { quest in
            guard
                let point = quest.floating,
                let alpha = alpha(at: simd_distance(point, frame.player)),
                let place = stagePoint(of: point, in: view)
            else { return nil }
            return HUDFloatingMarker(
                stagePoint: place, opacityPercent: alpha, isDoor: quest.isDoor
            )
        }
    }

    static func alpha(at distance: Float) -> Float? {
        guard distance < reach else { return nil }
        return 100 * min(1, (reach - distance) / (reach - fullAlphaDistance))
    }

    /// Stage pixels from the movie's top left corner; nil behind the camera. A point outside
    /// the movie is outside its frame too.
    static func stagePoint(of point: SIMD3<Float>, in view: View) -> SIMD2<Float>? {
        let clip = view.viewProjection * SIMD4(point, 1)
        guard clip.w > 0, view.aspect > 0 else { return nil }
        let height = Float(view.frameSize.yMax - view.frameSize.yMin)
            / SWFMovieRuntime.twipsPerPixel
        let viewport = SIMD2<Float>(view.aspect, 1) * height
        let onScreen = SIMD2(0.5 + 0.5 * clip.x / clip.w, 0.5 - 0.5 * clip.y / clip.w) * viewport
        let toViewport = SWFViewportMapping.twipsToPixels(
            frameSize: view.frameSize, viewportPixels: viewport, contentScale: view.movieScale
        )
        guard let toMovie = toViewport.inverted else { return nil }
        let twips = toMovie.apply(onScreen)
        let corner = SIMD2(Float(view.frameSize.xMin), Float(view.frameSize.yMin))
        return (twips - corner) / SWFMovieRuntime.twipsPerPixel
    }
}
