// Which room's lighting and image space show at the camera, and the blend from the
// last room to the new one. Pure. See docs/skyrim/formats/placed-references.md#room-lighting.

public import OpenSkyFormatsESM
import simd

/// A room's own lighting (`LNAM`) and image space (`INAM`).
nonisolated public struct RoomLight: Equatable, Sendable {
    /// The room whose values this box shows: itself, or the main room of its group.
    public let mainRoom: Int
    /// Nil keeps the cell's lighting.
    public let lighting: RenderLighting?
    /// Nil keeps the cell's image space.
    public let imageSpace: FormID?

    public init(mainRoom: Int, lighting: RenderLighting? = nil, imageSpace: FormID? = nil) {
        self.mainRoom = mainRoom
        self.lighting = lighting
        self.imageSpace = imageSpace
    }
}

/// One `IMGS` link and its share of the blend; a nil link counts as neutral.
nonisolated public struct ImageSpaceSlot: Equatable, Sendable {
    public let imageSpace: FormID?
    public let weight: Float

    public init(imageSpace: FormID?, weight: Float) {
        self.imageSpace = imageSpace
        self.weight = weight
    }
}

/// The current lighting room and the blend into it from the room before.
nonisolated public struct RoomLightingBlend: Equatable, Sendable {
    /// `fRoomLightingTransitionDuration`, in seconds.
    public var duration: Float = 3
    public private(set) var graph: RoomPortalGraph?
    /// The main room whose values show; nil for no room.
    public private(set) var room: Int?
    public private(set) var fromRoom: Int?
    public private(set) var elapsed: Float = 0

    public init() {}

    /// A new graph snaps to the room that holds `point`. A room change waits until
    /// the running blend ends.
    public mutating func advance(graph: RoomPortalGraph?, point: SIMD3<Float>, seconds: Float) {
        guard graph == self.graph else {
            self.graph = graph
            room = graph?.lightingRoom(at: point, previous: nil)
            fromRoom = room
            elapsed = duration
            return
        }
        guard let graph else { return }
        guard elapsed >= duration else {
            elapsed = min(duration, elapsed + max(0, seconds))
            return
        }
        let found = graph.lightingRoom(at: point, previous: room)
        guard found != room else { return }
        fromRoom = room
        room = found
        elapsed = 0
    }

    /// The smoothstep share of the new room, 0 to 1.
    public var amount: Float {
        guard duration > 0 else { return 1 }
        let progress = min(max(elapsed / duration, 0), 1)
        return progress * progress * (3 - 2 * progress)
    }

    /// The lighting that shows; nil when `cell` is nil, which keeps the exterior light.
    public func lighting(cell: RenderLighting?) -> RenderLighting? {
        guard let cell else { return nil }
        let target = light(room)?.lighting ?? cell
        let share = amount
        guard share < 1 else { return target }
        return (light(fromRoom)?.lighting ?? cell).mixed(with: target, amount: share)
    }

    /// The image space links that show, with their weights.
    public func imageSpaces(cell: FormID?) -> [ImageSpaceSlot] {
        let target = light(room)?.imageSpace ?? cell
        let share = amount
        guard share < 1 else { return [ImageSpaceSlot(imageSpace: target, weight: 1)] }
        return [
            ImageSpaceSlot(imageSpace: light(fromRoom)?.imageSpace ?? cell, weight: 1 - share),
            ImageSpaceSlot(imageSpace: target, weight: share)
        ]
    }

    private func light(_ index: Int?) -> RoomLight? {
        guard let index, let lights = graph?.lights, lights.indices.contains(index) else {
            return nil
        }
        return lights[index]
    }
}

nonisolated extension RenderLighting {
    /// Each value moved `amount` of the way from this lighting to `other`.
    public func mixed(with other: RenderLighting, amount: Float) -> RenderLighting {
        func mix(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> SIMD3<Float> {
            simd_mix(from, to, SIMD3(repeating: amount))
        }
        let from = directionalAmbient
        let to = other.directionalAmbient
        let direction = mix(directionalDirection, other.directionalDirection)
        var mixed = RenderLighting(
            ambientColor: mix(ambientColor, other.ambientColor),
            directionalAmbient: DirectionalAmbientColors(
                positiveX: mix(from.positiveX, to.positiveX),
                negativeX: mix(from.negativeX, to.negativeX),
                positiveY: mix(from.positiveY, to.positiveY),
                negativeY: mix(from.negativeY, to.negativeY),
                positiveZ: mix(from.positiveZ, to.positiveZ),
                negativeZ: mix(from.negativeZ, to.negativeZ)
            ),
            directionalDirection: simd_length(direction) > 1e-6
                ? simd_normalize(direction) : other.directionalDirection,
            directionalColor: mix(directionalColor, other.directionalColor),
            fog: Self.mixedFog(fog, other.fog, amount: amount)
        )
        mixed.lightFade = lightFade
        if lightFade != other.lightFade {
            let start = PointLightFade(distances: lightFade)
            let end = PointLightFade(distances: other.lightFade)
            mixed.lightFade = simd_mix(
                SIMD2(start.start, start.end), SIMD2(end.start, end.end), SIMD2(repeating: amount)
            )
        }
        return mixed
    }

    private static func mixedFog(
        _ from: FogParameters?,
        _ to: FogParameters?,
        amount: Float
    ) -> FogParameters? {
        guard let from, let to else { return amount < 0.5 ? from : to }
        func mix(_ first: Float, _ second: Float) -> Float {
            first + (second - first) * amount
        }
        return FogParameters(
            nearColor: simd_mix(from.nearColor, to.nearColor, SIMD3(repeating: amount)),
            farColor: simd_mix(from.farColor, to.farColor, SIMD3(repeating: amount)),
            nearDistance: mix(from.nearDistance, to.nearDistance),
            farDistance: mix(from.farDistance, to.farDistance),
            power: mix(from.power, to.power),
            maximum: mix(from.maximum, to.maximum)
        )
    }
}
