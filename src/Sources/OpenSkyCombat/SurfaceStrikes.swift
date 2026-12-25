// What a melee swing does to a wall or an object
// (docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object).

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import simd

/// One contact of a weapon that reached no actor, or only a ghost.
nonisolated public struct SurfaceSwing: Equatable, Sendable {
    static let radius: Float = 12
    static let bareHandsLength: Float = 64
    static let twoHandedLength: Float = 112
    static let otherLength: Float = 150
    /// Statics, animated statics, transparent objects, clutter, weapons, projectiles, trees,
    /// props, terrain, traps, ground, portals, and large debris.
    private static let solidLayers: Set<UInt8> = [1, 2, 3, 4, 5, 6, 9, 10, 13, 14, 17, 18, 20]

    /// Whether the ball meets a shape on this Havok layer. A shape that names none counts.
    public static func meets(layer: UInt8?) -> Bool {
        layer.map(solidLayers.contains) ?? true
    }

    public let attacker: ReferenceKey
    /// The player's camera, or an NPC's eyes.
    public let origin: SIMD3<Float>
    public let direction: SIMD3<Float>
    let weapon: MeleeWeaponProfile
    let isBash: Bool
    /// The hand whose weapon node moves; its grip gives the way the swing pushes.
    var hand = MeleeStrikeHand.right

    var isBareHanded: Bool {
        weapon.weapon == nil || weapon.weapon == MeleeImpactChoice.defaultUnarmedWeapon
    }

    /// The line the ball follows. A shield that bashes has no weapon record.
    func query(withShield: Bool) -> ShapeSweepQuery {
        .sphere(
            center: origin, radius: Self.radius, direction: direction,
            maximumDistance: length(withShield: withShield)
        )
    }

    private func length(withShield: Bool) -> Float {
        if withShield { return Self.otherLength }
        if isBareHanded { return isBash ? Self.otherLength : Self.bareHandsLength }
        let isTwoHanded = [.greatsword, .battleaxe].contains(weapon.handType)
        return isTwoHanded ? Self.twoHandedLength : Self.otherLength
    }
}

/// How a melee runtime strikes the world behind the actors.
@MainActor
public protocol SurfaceStriking {
    /// Keeps where `attacker` holds its weapons now, at the `preHitFrame` event of its swing.
    func noteGrips(of attacker: ReferenceKey)
    /// Plays the impact of `swing`, sends the struck object its hit event, and returns that
    /// object, which then takes the swing's damage.
    func strikeSurface(_ swing: SurfaceSwing) -> ReferenceKey?
    /// Whether `key` has the ghost flag, so a swing at it also tests the world.
    func isGhost(_ key: ReferenceKey) -> Bool
}

extension CombatSharedPart: SurfaceStriking {
    func noteGrips(of attacker: ReferenceKey) {
        CombatShared.SurfacePushes(shared: shared).noteGrips(of: attacker)
    }

    func strikeSurface(_ swing: SurfaceSwing) -> ReferenceKey? {
        CombatShared.SurfaceStrikes(shared: shared).strike(swing)
    }

    func isGhost(_ key: ReferenceKey) -> Bool {
        shared.world.movement.isGhost(key)
    }
}

extension CombatShared {
    struct SurfaceStrikes {
        let shared: CombatShared

        func strike(_ swing: SurfaceSwing) -> ReferenceKey? {
            let movement = shared.world.movement
            let shield = swing.isBash ? shared.strikes.shieldArmor(of: swing.attacker) : nil
            let query = swing.query(withShield: shield != nil)
            guard
                let hit = movement.strikeSurface(query),
                !meetsActor(on: query, before: hit.distance, attacker: swing.attacker)
            else { return nil }
            CombatShared.SurfacePushes(shared: shared).push(swing, struck: hit)
            let object = movement.destructibleKey(reference: hit.reference)
            if let object {
                movement.objectWasHit(ScriptHitEvent(
                    target: object, aggressor: swing.attacker,
                    source: shield?.formID ?? swing.weapon.weapon
                        ?? MeleeImpactChoice.defaultUnarmedWeapon
                ))
            }
            if let impact = impact(of: swing, shield: shield, on: hit) {
                shared.pendingCommands.append(.strikeSurface(impact, at: hit.position))
            }
            return object
        }

        private func meetsActor(
            on query: ShapeSweepQuery, before distance: Float, attacker: ReferenceKey
        ) -> Bool {
            var targets = shared.world.residentActors().map {
                MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule)
            }
            if let player = shared.world.playerAttacker {
                targets.append(MeleeTarget(
                    key: player.key, feet: player.feet, capsule: player.capsule
                ))
            }
            let nearest = MeleeHitDetector.hits(swing: query, targets: targets, attacker: attacker)
            return nearest.first.map { $0.distance < distance } ?? false
        }

        private func impact(
            of swing: SurfaceSwing, shield: Armor?, on hit: ShapeSweepHit
        ) -> SurfaceStrikeImpact? {
            var own = swing.isBareHanded ? nil : swing.weapon.impactDataSet
            if swing.isBash {
                own = shield.map(\.details.bashImpactDataSet) ?? swing.weapon.bashImpactDataSet
            }
            let usesUnarmed = swing.isBareHanded && !swing.isBash || swing.isBash && own == nil
            let unarmed = shared.items?.weapon(MeleeImpactChoice.defaultUnarmedWeapon)
            guard
                let set = usesUnarmed ? unarmed?.impactDataSet : own,
                let impact = shared.impacts?.namedImpact(dataSet: set, material: hit.material)
            else { return nil }
            return SurfaceStrikeImpact(
                impact: impact, normal: hit.normal, usesUnarmedSet: usesUnarmed
            )
        }
    }
}
