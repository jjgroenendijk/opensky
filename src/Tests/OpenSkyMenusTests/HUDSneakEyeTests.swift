// The HUD shows, moves, and hides the sneak eye of its movie. The movie is built in code,
// with the clip names and labels of docs/skyrim/ui/hud.md#the-sneak-eye.

import OpenSkyEngineTesting
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRendering
import Testing

@MainActor
struct HUDSneakEyeTests {
    private struct Started {
        let hud: HUDCoordinator
        let runtime: SWFMovieRuntime
        /// The coordinator holds it weakly.
        let world: FakeSWFLayerWorld

        @MainActor
        func frame(_ path: String) throws -> Int {
            try #require(runtime.node(atPath: path, from: runtime.root)).currentFrame
        }

        @MainActor
        func text() throws -> String? {
            let field = try #require(
                runtime.node(atPath: HUDMovieBridge.sneakTextPath, from: runtime.root)
            )
            return runtime.text(of: field)
        }
    }

    private static func sprite(
        _ id: UInt16, frames: UInt16 = 1, labels: [UInt16: String] = [:],
        children: [(UInt16, String)] = []
    ) -> SWFFixture.Tag {
        var tags = children.enumerated().map { index, child in
            SWFDisplayFixture.placeObject2Tag(SWFDisplayFixture.Place2(
                depth: UInt16(index + 1), characterId: child.0, name: child.1
            ))
        }
        for frame in 0 ..< frames {
            if let label = labels[frame] {
                tags.append(SWFDisplayFixture.frameLabelTag(label))
            }
            tags.append(SWFDisplayFixture.showFrameTag)
        }
        return SWFDisplayFixture.spriteTag(characterId: id, frameCount: frames, tags: tags)
    }

    private static func movie() throws -> SWFMovieRuntime {
        let runtime = try SWFRuntimeFixture.started(tags: [
            sprite(1),
            sprite(2, children: [(1, "SneakTextInstance")]),
            sprite(3, frames: 45, labels: [10: "Start"], children: [(2, "SneakTextClip")]),
            sprite(4, frames: 120),
            sprite(
                5, frames: 10, labels: [2: "FadeIn", 5: "FadeOut"],
                children: [(4, "SneakAnimInstance"), (3, "SneakTextHolder")]
            ),
            sprite(
                6, frames: 2, labels: [0: "Normal", 1: "Alert"],
                children: [(5, "StealthMeterInstance")]
            ),
            SWFDisplayFixture.placeObject2Tag(SWFDisplayFixture.Place2(
                characterId: 6, name: "HUDMovieBaseInstance"
            )),
            SWFDisplayFixture.showFrameTag
        ])
        let target = try #require(
            runtime.node(atPath: HUDMovieBridge.targetPath, from: runtime.root)
        )
        for name in HUDMovieBridge.requiredEntryPoints {
            AS2Runtime.method(runtime.runtime, on: target.object, name: name) { _ in .undefined }
        }
        return runtime
    }

    private static func started(eye: Int? = nil, isAlert: Bool = false) throws -> Started {
        let port = try #require(FakeRendererPort())
        let runtime = try movie()
        port.swfHUDRuntime = runtime
        let world = FakeSWFLayerWorld(renderer: port)
        let hud = try HUDCoordinator(movies: ImmediateMovies(), world: world)
        hud.updateSneakEye(eye)
        hud.updateAlert(isAlert)
        hud.start()
        #expect(hud.isLoaded)
        return Started(hud: hud, runtime: runtime, world: world)
    }

    @Test func anEyeThatStartsToShowFadesInWithoutAText() throws {
        let started = try Self.started()
        started.hud.updateSneakEye(100)
        #expect(started.hud.shownSneakEye == 100)
        #expect(try started.frame(HUDMovieBridge.sneakEyePath) == 2)
        #expect(try started.frame(HUDMovieBridge.sneakEyeAnimationPath) == 100)
        #expect(try started.frame(HUDMovieBridge.sneakTextHolderPath) != 10)
    }

    @Test func theEyeMovesAndSendsATextAtEachEnd() throws {
        let started = try Self.started()
        started.hud.updateSneakEye(0)
        started.hud.updateSneakEye(30)
        #expect(try started.frame(HUDMovieBridge.sneakEyeAnimationPath) == 29)
        #expect(try started.frame(HUDMovieBridge.sneakTextHolderPath) != 10)
        started.hud.updateSneakEye(100)
        #expect(try started.text() == "$DETECTED")
        #expect(try started.frame(HUDMovieBridge.sneakTextHolderPath) == 10)
        started.hud.updateSneakEye(0)
        #expect(try started.text() == "$HIDDEN")
        #expect(try started.frame(HUDMovieBridge.sneakEyeAnimationPath) == 0)
    }

    @Test func anEyeThatStopsToShowFadesOut() throws {
        let started = try Self.started()
        started.hud.updateSneakEye(0)
        started.hud.updateSneakEye(nil)
        #expect(started.hud.shownSneakEye == nil)
        #expect(try started.frame(HUDMovieBridge.sneakEyePath) == 5)
    }

    @Test func aMovieThatStartsAgainShowsTheEye() throws {
        let started = try Self.started(eye: 60)
        #expect(try started.frame(HUDMovieBridge.sneakEyePath) == 2)
        #expect(try started.frame(HUDMovieBridge.sneakEyeAnimationPath) == 59)
    }

    /// The red look stays through a movie that starts again.
    @Test func aBadPlaceForACastTurnsTheHUDToItsAlertFrame() throws {
        let started = try Self.started()
        started.hud.updateAlert(true)
        #expect(started.hud.shownAlert)
        #expect(try started.frame(HUDMovieBridge.targetPath) == 1)
        started.hud.updateAlert(false)
        #expect(try started.frame(HUDMovieBridge.targetPath) == 0)
        #expect(try Self.started(isAlert: true).frame(HUDMovieBridge.targetPath) == 1)
    }

    @Test(arguments: [(0, 0), (1, 0), (50, 49), (99, 98), (100, 100)])
    func theFrameIsTheWholePartOfTheScaledValue(_ sample: (eye: Int, frame: Int)) {
        #expect(HUDMovieBridge.sneakEyeFrame(sample.eye) == sample.frame)
    }
}
