// The turn of the perk sky's ring while a direction is held, and how it runs out
// after the release. See docs/skyrim/ui/perk-sky.md.

import Foundation

nonisolated struct PerkSkyTurn: Equatable, Sendable {
    /// Radians between two ring slots.
    static let slot = PerkSkyLayout.slotDegrees * .pi / 180
    /// The turn ends below this speed, in radians a second.
    static let leastSpeed: Float = 0.01
    /// The factor on a speed below the limit, once a frame after the release.
    static let releaseGain: Float = 1.3

    /// Radians past slot 0, clockwise seen from above. It is not wrapped.
    private(set) var angle: Float = 0
    /// Radians a second, positive to the right.
    private(set) var speed: Float = 0
    /// 1 to the right, -1 to the left, 0 without a held key.
    private(set) var held: Float = 0
    private var startSpeed: Float = 0
    private var heldSeconds: Float = 0
    /// A key that went down and up between two frames still counts for one.
    private var releasesNext = false
    private var lastTick: Double?

    var degrees: Float {
        angle * 180 / .pi
    }

    /// The ring slot nearest to the angle, of `count` slots.
    func nearestSlot(of count: Int) -> Int {
        guard count > 0 else { return 0 }
        let slot = Int((angle / Self.slot).rounded()) % count
        return slot < 0 ? slot + count : slot
    }

    /// A key repeat of the held direction changes nothing.
    mutating func hold(_ direction: Float) {
        guard direction != held else { return }
        held = direction
        startSpeed = speed
        heldSeconds = 0
        releasesNext = false
    }

    mutating func release(_ direction: Float) {
        guard held == direction else { return }
        if heldSeconds > 0 {
            held = 0
        } else {
            releasesNext = true
        }
    }

    /// Stands still on `slot`, as the ring does behind a tree or a question.
    mutating func settle(on slot: Int) {
        (held, speed) = (0, 0)
        angle = Float(slot) * Self.slot
    }

    mutating func update(now: Double, settings: PerkSkySettings) {
        let seconds = Float(max(0, min(0.25, now - (lastTick ?? now))))
        lastTick = now
        guard seconds > 0 else { return }
        if held != 0 {
            heldSeconds += seconds
            let ramp = sin(.pi / 2 * min(1, heldSeconds / settings.rotationRampSeconds))
            speed = startSpeed + (held * settings.radiansPerSecond - startSpeed) * ramp
            angle += speed * seconds
            if releasesNext {
                held = 0
            }
        } else if speed != 0 {
            runOut(seconds: seconds, greatest: settings.radiansPerSecond)
        }
    }

    /// One frame toward the next anchor in the turn's direction. The limit falls with
    /// the part of the slot that is left.
    private mutating func runOut(seconds: Float, greatest: Float) {
        let direction: Float = speed < 0 ? -1 : 1
        let ahead = angle * direction / Self.slot
        let left = ahead.rounded(.up) - ahead
        let limit = greatest * left
        let present = abs(speed)
        let next = present > limit ? limit : present * Self.releaseGain
        guard next >= Self.leastSpeed else {
            speed = 0
            return
        }
        guard next * seconds < left * Self.slot else {
            angle += left * Self.slot * direction
            speed = 0
            return
        }
        speed = next * direction
        angle += next * seconds * direction
    }
}
