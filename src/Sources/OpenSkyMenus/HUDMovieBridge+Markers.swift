// The compass markers and the floating quest markers of `Interface\hudmenu.swf`
// (docs/skyrim/ui/compass-markers.md).

import OpenSkyFormatsSWF
import OpenSkyMenusInterface
import simd

nonisolated extension HUDCompassMarkerKind {
    /// The member of the movie that holds the marker's first type value.
    var movieProperty: String {
        switch self {
        case .location: "CompassMarkerLocations"
        case .quest: "CompassMarkerQuest"
        case .questDoor: "CompassMarkerQuestDoor"
        case .enemy: "CompassMarkerEnemy"
        case .undiscovered: "CompassMarkerUndiscovered"
        case .playerSet: "CompassMarkerPlayerSet"
        }
    }

    /// The `TNAM` type counts on from the first type value, which is a frame of the icons.
    var icon: UInt8 {
        switch self {
        case let .location(icon), let .undiscovered(icon): icon
        case .quest, .questDoor, .enemy, .playerSet: 0
        }
    }
}

nonisolated extension HUDMovieBridge {
    static let floatingMarkersPath = targetPath + "/FloatingQuestMarkerInstance"
    static let floatingMarkerLinkage = "quest target_HUD"

    static func setCompassMarkers(_ markers: [HUDCompassMarker], runtime: SWFMovieRuntime) {
        guard let target = runtime.node(atPath: targetPath, from: runtime.root) else {
            runtime.runtime.noteMissing(targetPath)
            return
        }
        let values = markers.flatMap { marker -> [AS2Value] in
            guard let first = number(marker.kind.movieProperty, of: target, in: runtime) else {
                return []
            }
            return [
                .number(Double(normalizedDegrees(marker.headingDegrees))),
                .number(Double(marker.opacityPercent)),
                .number(Double(first) + Double(marker.kind.icon)),
                .number(Double(marker.scalePercent))
            ]
        }
        let movieArray = runtime.runtime.makeArray(values)
        target.object.assign(.object(movieArray), for: "CompassTargetDataA")
        runtime.markDirty()
        runtime.callMovie("SetCompassMarkers", atPath: targetPath, arguments: [])
    }

    /// Shows clip `target<n>` for the marker at place n of `markers` and hides the others. A
    /// marker outside the movie's rectangle does not show.
    static func setFloatingMarkers(_ markers: [HUDFloatingMarker?], runtime: SWFMovieRuntime) {
        guard
            let target = runtime.node(atPath: targetPath, from: runtime.root),
            let holder = runtime.node(atPath: floatingMarkersPath, from: runtime.root),
            let toHolder = runtime.transform(of: holder)?.inverted
        else {
            runtime.runtime.noteMissing(floatingMarkersPath)
            return
        }
        for index in 0 ..< CompassRules.maximumQuestTargets {
            let name = "target\(index)"
            let known = runtime.node(atPath: "\(floatingMarkersPath)/\(name)", from: runtime.root)
            let marker = index < markers.count ? markers[index] : nil
            guard let marker, isInside(marker.stagePoint, of: target, in: runtime) else {
                if let known {
                    runtime.setDisplayProperty(.visible, of: known, to: .boolean(false))
                }
                continue
            }
            guard
                let clip = known ?? runtime.attach(
                    linkage: floatingMarkerLinkage, into: holder, depth: UInt16(index + 1),
                    name: name
                )
            else { return }
            let place = toHolder.apply(marker.stagePoint * SWFMovieRuntime.twipsPerPixel)
                / SWFMovieRuntime.twipsPerPixel
            runtime.gotoLabel(marker.isDoor ? "QuestDoor" : "Quest", of: clip, play: false)
            runtime.setDisplayProperty(.positionX, of: clip, to: .number(Double(place.x)))
            runtime.setDisplayProperty(.positionY, of: clip, to: .number(Double(place.y)))
            runtime.setDisplayProperty(
                .alpha, of: clip, to: .number(Double(marker.opacityPercent))
            )
            runtime.setDisplayProperty(.visible, of: clip, to: .boolean(true))
        }
    }

    /// The movie's `InitExtensions` sets the corners of the rectangle.
    private static func isInside(
        _ point: SIMD2<Float>, of target: SWFDisplayObject, in runtime: SWFMovieRuntime
    ) -> Bool {
        guard
            let left = number("TopLeftRefX", of: target, in: runtime),
            let top = number("TopLeftRefY", of: target, in: runtime),
            let right = number("BottomRightRefX", of: target, in: runtime),
            let bottom = number("BottomRightRefY", of: target, in: runtime)
        else { return false }
        return point.x >= left && point.x <= right && point.y >= top && point.y <= bottom
    }

    private static func number(
        _ name: String, of target: SWFDisplayObject, in runtime: SWFMovieRuntime
    ) -> Float? {
        target.object.lookup(name).map {
            Float(runtime.runtime.coercion.toNumber($0.property.value))
        }
    }
}
