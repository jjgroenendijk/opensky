// How the perk sky camera moves between the ring and a star, and from star to star.
// See docs/skyrim/ui/perk-sky.md#camera.

import Foundation
import simd

nonisolated struct PerkSkyMotion: Equatable, Sendable {
    /// Seconds for each move.
    static let moveSeconds: Double = 1

    private struct Move: Equatable {
        let from: PerkSkyCamera
        let started: Double
    }

    /// The star the camera stands at or moves to; nil on the ring.
    private(set) var star: UInt32?
    private(set) var isMoving = false
    private var move: Move?
    private var last: PerkSkyCamera?

    /// The camera at `now`. A new `star` starts a move from where the camera is.
    mutating func camera(
        now: Double, ring: PerkSkyCamera, star goal: (node: UInt32, camera: PerkSkyCamera)?
    ) -> PerkSkyCamera {
        if goal?.node != star {
            star = goal?.node
            move = Move(from: last ?? ring, started: now)
        }
        let place = goal?.camera ?? ring
        var camera = place
        isMoving = false
        if let move {
            let part = Float(max(0, now - move.started) / Self.moveSeconds)
            if part < 1 {
                let blend = goal == nil ? sin(.pi / 2 * part) : (1 - cos(.pi * part)) / 2
                camera.eye = simd_mix(move.from.eye, place.eye, SIMD3(repeating: blend))
                camera.target = simd_mix(move.from.target, place.target, SIMD3(repeating: blend))
                isMoving = true
            } else {
                self.move = nil
            }
        }
        last = camera
        return camera
    }
}
