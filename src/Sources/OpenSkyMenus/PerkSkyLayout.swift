// Where the perk sky puts each star and line, and where its camera stands. All
// positions are in the space of `intperkskydome.nif`: the ring of `Point00` to
// `Point17` lies flat around the origin, and +Z is up. See docs/skyrim/ui/perk-sky.md.

import Foundation
import OpenSkyProgressionInterface
import simd

nonisolated struct PerkSkyStar: Equatable, Sendable {
    let node: UInt32
    let position: SIMD3<Float>
    let state: PerkStarState
}

nonisolated struct PerkSkyLine: Equatable, Sendable {
    let parent: UInt32
    let child: UInt32
    let from: SIMD3<Float>
    let to: SIMD3<Float>
    let state: PerkLineState
}

nonisolated struct PerkSkyCamera: Equatable, Sendable {
    var eye: SIMD3<Float>
    var target: SIMD3<Float>
    var up: SIMD3<Float> = [0, 0, 1]
}

nonisolated enum PerkSkyLayout {
    /// Degrees between two ring slots, as the movie's `SKILL_ANGLE`.
    static let slotDegrees: Float = 20
    /// The dome's ring radius, used when the mesh lacks a `Point` node.
    static let ringRadius: Float = 99.34
    /// Seconds the ring camera takes to the ring's centre after `CameraIntro`.
    static let settleSeconds = 0.3

    static func anchorName(slot: Int) -> String {
        unsafe String(format: "Point%02d", slot)
    }

    /// Turns a vector from the frame of the skill ahead into dome space. Slots go
    /// clockwise seen from above, so slot 1 is to the right of slot 0.
    static func rotate(_ vector: SIMD3<Float>, yawDegrees: Float) -> SIMD3<Float> {
        simd_quatf(angle: -yawDegrees * .pi / 180, axis: [0, 0, 1]).act(vector)
    }

    static func defaultAnchor(slot: Int) -> SIMD3<Float> {
        rotate([0, ringRadius, 0], yawDegrees: Float(slot) * slotDegrees)
    }

    /// The stars of one tree, grown up from its anchor. `selected` is the box the
    /// tree page has on; nil on the ring.
    static func stars(
        _ perks: [SkillsMenuPerk], at place: (slot: Int, anchor: SIMD3<Float>), selected: UInt32?,
        settings: PerkSkySettings
    ) -> [PerkSkyStar] {
        let parents = parentMap(perks)
        let owned = Set(perks.filter(\.isOwned).map(\.node))
        let highest = highestColumn(perks)
        return perks.map { perk in
            let state: PerkStarState = if perk.node == selected {
                .selected
            } else if perk.isOwned {
                .owned
            } else if isReachable(perk.node, parents: parents, owned: owned) {
                .unlocked
            } else {
                .locked
            }
            return PerkSkyStar(
                node: perk.node,
                position: position(
                    perk, highestColumn: highest, at: place, settings: settings
                ),
                state: state
            )
        }
    }

    /// One line per connection inside the tree, lit once its upper end can be bought.
    static func lines(_ perks: [SkillsMenuPerk], stars: [PerkSkyStar]) -> [PerkSkyLine] {
        let positions = Dictionary(
            stars.map { ($0.node, $0.position) }, uniquingKeysWith: { first, _ in first }
        )
        let owned = Set(perks.filter(\.isOwned).map(\.node))
        return perks.flatMap { perk in
            perk.connections.compactMap { child -> PerkSkyLine? in
                guard let from = positions[perk.node], let to = positions[child] else {
                    return nil
                }
                return PerkSkyLine(
                    parent: perk.node, child: child, from: from, to: to,
                    state: owned.contains(perk.node) ? .unlocked : .locked
                )
            }
        }
    }

    static func highestColumn(_ perks: [SkillsMenuPerk]) -> Float {
        Float(perks.map(\.column).max() ?? 0)
    }

    /// A star's place, in the frame of its `Point` node: +X right, +Y out from the ring's
    /// centre, +Z up. The column is subtracted, so a higher one stands further left.
    static func position(
        _ perk: SkillsMenuPerk, highestColumn: Float, at place: (slot: Int, anchor: SIMD3<Float>),
        settings: PerkSkySettings
    ) -> SIMD3<Float> {
        let (slot, anchor) = place
        let step = settings.starIncrement
        let local = SIMD3<Float>(
            (highestColumn / 2 - perk.gridX) * step.x,
            perk.gridY * step.y,
            settings.starZInitialOffset - perk.gridY * step.z
        )
        return anchor + rotate(local, yawDegrees: Float(slot) * slotDegrees)
    }

    /// A box with no parent in the tree hangs off the entry node, so it is always reachable.
    static func isReachable(
        _ node: UInt32, parents: [UInt32: [UInt32]], owned: Set<UInt32>
    ) -> Bool {
        guard let above = parents[node], !above.isEmpty else { return true }
        return above.contains(where: owned.contains)
    }

    static func parentMap(_ perks: [SkillsMenuPerk]) -> [UInt32: [UInt32]] {
        let nodes = Set(perks.map(\.node))
        var parents: [UInt32: [UInt32]] = [:]
        for perk in perks {
            for child in perk.connections where nodes.contains(child) {
                parents[child, default: []].append(perk.node)
            }
        }
        return parents
    }

    /// The ring camera at `eye`. It looks at the place `anchor` has once the turn has
    /// gone `ahead` degrees past it.
    static func ringCamera(
        eye: SIMD3<Float>, anchor: SIMD3<Float>, ahead: Float, settings: PerkSkySettings
    ) -> PerkSkyCamera {
        PerkSkyCamera(
            eye: eye, target: rotate(anchor, yawDegrees: ahead) + settings.skillsLookAt
        )
    }

    /// The camera at a star: its offset turns with the tree, and its look-at does not.
    static func starCamera(
        _ star: SIMD3<Float>, slot: Int, settings: PerkSkySettings
    ) -> PerkSkyCamera {
        PerkSkyCamera(
            eye: star
                + rotate(settings.starCameraOffset, yawDegrees: Float(slot) * slotDegrees),
            target: star + settings.starLookAt
        )
    }
}
