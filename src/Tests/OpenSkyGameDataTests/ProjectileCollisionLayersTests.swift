// Which Havok layers stop a projectile, from synthetic `COLL` records.
// See docs/skyrim/combat/projectiles.md#what-stops-a-projectile.

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct ProjectileCollisionLayersTests {
    /// Each layer's record has its index as FormID. The arrow and spell layers name the
    /// static, the trigger, and one small-transparent layer; the cone's names nothing solid.
    private static func layers() throws -> ProjectileCollisionLayers {
        let links: [UInt32: [UInt32]] = [
            1: [], 12: [], 23: [], 24: [], 26: [], 28: [],
            6: [1, 12, 23, 24, 26], 7: [1, 12, 24, 28], 38: [12], 40: [1]
        ]
        return try ProjectileCollisionLayers(links.reduce(into: [:]) { layers, entry in
            layers[entry.key] = try layer(
                entry.key, flags: entry.key == 40 ? 0x01 : 0, links: entry.value
            )
        })
    }

    private static func layer(
        _ index: UInt32, flags: UInt32, links: [UInt32]
    ) throws -> CollisionLayer {
        var bnam = Data()
        bnam.appendUInt32(index)
        var gnam = Data()
        gnam.appendUInt32(flags)
        var cnam = Data()
        links.forEach { cnam.appendUInt32($0) }
        let data = ESMFixture.field("BNAM", bnam) + ESMFixture.field("GNAM", gnam)
            + (links.isEmpty ? Data() : ESMFixture.field("CNAM", cnam))
        return try CollisionLayer(
            record: ESMFixture.parseRecord(ESMFixture.record("COLL", formID: index, data: data)),
            localized: false
        )
    }

    private static func solid(
        _ kind: Projectile.Kind, flags: Projectile.Flags = [], layer: FormID? = nil
    ) throws -> Set<UInt8>? {
        try layers().profile(of: Projectile(
            formID: FormID(100), flags: flags, kind: kind, gravityFactor: 0, speed: 1000,
            range: 1000, collisionLayer: layer
        )).solidLayers
    }

    @Test func aProjectileWithoutALayerGetsOneByItsType() throws {
        #expect(try Self.solid(.arrow) == [1])
        #expect(try Self.solid(.flame) == [1])
        #expect(try #require(try Self.solid(.cone)).isEmpty)
        #expect(try Self.solid(.arrow, layer: FormID(40)) == [1])
    }

    @Test func onlyALobberAndAPlainMissileMeetSmallTransparentBodies() throws {
        #expect(try Self.solid(.lobber) == [1, 26, 28])
        #expect(try Self.solid(.missile) == [1, 26, 28])
        #expect(try Self.solid(.missile, flags: .hitscan) == [1])
        #expect(try Self.solid(.missile, flags: .passThroughSmallTransparent) == [1])
        #expect(try Self.solid(.beam) == [1])
    }

    @Test func aTriggerLayerMarksTheProjectile() throws {
        let rune = try Self.layers().profile(of: Projectile(
            formID: FormID(100), gravityFactor: 0, speed: 0, range: 0, collisionLayer: FormID(40)
        ))
        #expect(rune.isOnTriggerLayer)
    }
}
