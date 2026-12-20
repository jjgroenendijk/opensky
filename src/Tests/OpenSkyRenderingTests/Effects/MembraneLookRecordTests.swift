// A membrane look read from a whole EFSH record: fill keys, scroll, scale, and flags
// (docs/skyrim/formats/effect-shaders.md).

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyRendering
import Testing

struct MembraneLookRecordTests {
    @Test func aRecordGivesItsKeysScrollScaleAndPaletteFlags() throws {
        let look = try #require(MembraneLook(shader: Self.shader([
            .fillColorKey1: .color(255, 0, 0), .fillColorKey2: .color(0, 0, 255),
            .fillColorKey2Scale: .float(3), .fillColorKey2Time: .float(2),
            .fillColorKey1Time: .float(1), .fillAnimationSpeedU: .float(-0.5),
            .fillTextureScaleU: .float(1), .fillTextureScaleV: .float(2),
            .flags: .word(0x02 | 0x04 | 0x20)
        ])))
        // A full DATA always holds key 3; here it is black at time 0, so it keeps time 2.
        #expect(look.fillKeys.count == 3)
        #expect(look.fillKeys[1].scale == 3)
        #expect(look.fillKeys.map(\.time) == [1, 2, 2])
        #expect(look.fillScroll == SIMD2(-0.5, 0))
        #expect(look.fillScale == SIMD2(1, 2))
        #expect(look.paletteColor && look.paletteAlpha && look.skinOnly)
        #expect(!look.bloodGeometry)
    }

    @Test func theBloodGeometryFlagLimitsAWeaponMembrane() throws {
        let look = try #require(MembraneLook(shader: Self.shader([
            .fillColorKey1: .color(255, 0, 0), .flags: .word(EffectShader.bloodGeometryFlag)
        ])))
        #expect(look.bloodGeometry)
        #expect(MembraneTarget.actorWeapon(1).isWeapon && !MembraneTarget.actor(1).isWeapon)
    }

    @Test func aKeyTimeNeverGoesBack() throws {
        let look = try #require(MembraneLook(shader: Self.shader([
            .fillColorKey1: .color(255, 0, 0), .fillColorKey1Time: .float(4),
            .fillColorKey2: .color(0, 255, 0), .fillColorKey2Time: .float(1),
            .fillColorKey3Time: .float(9), .fillAnimationSpeedV: .float(.nan)
        ])))
        #expect(look.fillKeys.map(\.time) == [4, 4, 9])
        #expect(look.fillScroll == .zero)
    }

    @Test func theNoMembraneFlagGivesNoLook() throws {
        #expect(try MembraneLook(shader: Self.shader([
            .fillColorKey1: .color(255, 0, 0), .flags: .word(0x01)
        ])) == nil)
    }

    private enum Value {
        case float(Float)
        case word(UInt32)
        case color(UInt8, UInt8, UInt8)
    }

    /// A 400-byte DATA with every member 0 except `values`.
    private static func shader(_ values: [EffectShaderMember: Value]) throws -> EffectShader {
        var data = Data()
        for member in EffectShaderMember.allCases.prefix(100) {
            switch values[member] {
            case let .float(value): data.appendFloat32(value)
            case let .word(value): data.appendUInt32(value)
            case let .color(red, green, blue): data.append(contentsOf: [red, green, blue, 0])
            case nil: data.appendUInt32(0)
            }
        }
        return try EffectShader(record: ESMFixture.record("EFSH", fields: [("DATA", data)]))
    }
}
