// The game's decal limits: the spacing rule, the distance from the player, the per-frame
// cap, the lifetime, and the specular exponent in the shader mode.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyRenderCore
import simd
import Testing

struct DecalRuntimeLimitTests {
    /// A 16-unit square decal, so the spacing reach is (16 + 16)² / 16 = 64, 8 units.
    static let square = DecalLook(
        texture: "textures/decals/scorch.dds",
        decal: DecalData(width: 16 ... 16, height: 16 ... 16, flags: .noSubtextures)
    )
    private let up = SIMD3<Float>(0, 0, 1)

    @Test func aHitCloseToAnOldDecalIsRefusedAndFarOneIsPlaced() throws {
        let look = try #require(Self.square)
        var runtime = DecalRuntime()
        try #require(runtime.place(look, at: .zero, normal: up) != nil)
        #expect(runtime.place(look, at: SIMD3(8, 0, 0), normal: up) == nil)
        #expect(runtime.place(look, at: SIMD3(8.1, 0, 0), normal: up) != nil)
        #expect(runtime.decals.count == 2)
    }

    @Test func aRefusedHitDoesNotCountForTheFrame() throws {
        let look = try #require(Self.square)
        var runtime = DecalRuntime()
        runtime.perFrameLimit = 2
        runtime.place(look, at: .zero, normal: up)
        for _ in 0 ..< 5 {
            runtime.place(look, at: SIMD3(1, 0, 0), normal: up)
        }
        #expect(runtime.place(look, at: SIMD3(100, 0, 0), normal: up) != nil)
        #expect(runtime.place(look, at: SIMD3(200, 0, 0), normal: up) == nil)
    }

    /// Blood spacing divides by the placement radius; 0 or less turns the rule off.
    @Test func thePlacementRadiusIsTheSpacingDivisor() throws {
        let look = try #require(Self.square)
        var runtime = DecalRuntime()
        runtime.place(look, at: .zero, normal: up)
        // (16 + 16)² / 16 = 64, so 8 units away is crowded and 9 is not.
        #expect(runtime.place(look, at: SIMD3(8, 0, 0), normal: up) == nil)
        #expect(runtime.place(look, at: SIMD3(0, 9, 0), normal: up) != nil)
        // A radius of 1024 makes the reach 1, so a decal 2 units away is placed.
        #expect(runtime.place(look, at: SIMD3(2, 9, 0), normal: up, spacing: 1024) != nil)
        #expect(runtime.place(look, at: .zero, normal: up, spacing: 0) != nil)
        #expect(runtime.place(look, at: .zero, normal: up, spacing: nil) != nil)
    }

    @Test func aHitBeyondTheDecalDistanceOfThePlayerIsNotPlaced() throws {
        let look = try #require(Self.square)
        var runtime = DecalRuntime()
        let player = SIMD3<Float>(0, 0, 0)
        #expect(runtime.place(look, at: SIMD3(800, 0, 0), normal: up, viewer: player) != nil)
        #expect(runtime.place(look, at: SIMD3(0, 801, 0), normal: up, viewer: player) == nil)
        #expect(DecalRuntime.defaultDistance == 800)
    }

    @Test func theDefaultsAreTheGames() {
        let runtime = DecalRuntime()
        #expect(runtime.limit == 1000)
        #expect(runtime.perFrameLimit == 100)
        #expect(runtime.lifetime == 30)
        let skin = SkinDecalRuntime()
        #expect(skin.decals.limit == 100)
        #expect(skin.decals.perFrameLimit == 25)
        #expect(skin.decals.maximumDistance == nil)
    }

    @Test func aDecalGoesAfterItsLifetime() throws {
        let look = try #require(Self.square)
        var runtime = DecalRuntime()
        runtime.place(look, at: .zero, normal: up)
        let early = runtime.advance(29)
        #expect(!early)
        runtime.place(look, at: SIMD3(100, 0, 0), normal: up)
        let expired = runtime.advance(1)
        #expect(expired)
        #expect(runtime.decals.count == 1)
    }

    @Test func theShaderModeCarriesTheSpecularExponent() throws {
        var look = try #require(Self.square)
        look.blends = true
        look.isLit = true
        look.specular = 20
        #expect(look.shaderMode == 1 + 4 + 8 * 20)
        look.specular = .infinity
        #expect(look.shaderMode == 5)
    }
}
