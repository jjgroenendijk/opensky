// The fades of `Enable(true)` and `Disable(true)`:
// docs/skyrim/scripting/papyrus-activation.md#enable-and-disable.

import OpenSkyFormatsESM
@testable import OpenSkyScripting
import Testing

@MainActor
struct ObjectFadesTests {
    private static let object = ReferenceKey.generated(1)

    /// Runs `frames` frames of 0.1 seconds and returns all that ended.
    private static func run(
        _ fades: inout ObjectFades, frames: Int, drawing: ObjectFades.Drawing = .inView
    ) -> ObjectFades.Ends {
        var all = ObjectFades.Ends()
        for _ in 0 ..< frames {
            let ends = fades.advance(by: 0.1) { _ in drawing }
            all.shown += ends.shown
            all.gone += ends.gone
            all.calls += ends.calls
        }
        return all
    }

    private static func faded(_ fades: ObjectFades) -> Float {
        fades.amounts[object] ?? 0
    }

    @Test func disableTakesTwoSecondsAndEnableOnePointTwo() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        #expect(Self.run(&fades, frames: 10) == ObjectFades.Ends())
        #expect(abs(Self.faded(fades) - 0.5) < 0.001)
        let out = Self.run(&fades, frames: 11)
        #expect(out.gone == [Self.object])
        #expect(out.calls == [7])

        fades.start(Self.object, fadesIn: true, from: 0, call: 8)
        #expect(Self.faded(fades) == 1)
        #expect(Self.run(&fades, frames: 11) == ObjectFades.Ends())
        let shown = Self.run(&fades, frames: 2)
        #expect(shown.shown == [Self.object])
        #expect(shown.calls == [8])
        #expect(fades.isEmpty)
    }

    @Test func oneFrameAddsATenthAtMost() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: nil)
        _ = fades.advance(by: 1) { _ in .inView }
        #expect(abs(Self.faded(fades) - 0.1) < 0.001)
    }

    @Test func anObjectThatIsNotDrawnWaitsForTheTimeLimit() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        #expect(Self.run(&fades, frames: 48, drawing: .outOfView) == ObjectFades.Ends())
        #expect(Self.faded(fades) == 0)
        let ends = Self.run(&fades, frames: 4, drawing: .outOfView)
        #expect(ends.gone == [Self.object])
        #expect(ends.calls == [7])
    }

    /// The example of the page: 40 % shown, so the rest takes 0.72 seconds.
    @Test func theOppositeCallGoesOnFromTheShareThatIsShown() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        _ = Self.run(&fades, frames: 12)
        fades.start(Self.object, fadesIn: true, from: 0, call: 8)
        #expect(fades.fadesIn(Self.object) == true)
        #expect(abs(Self.faded(fades) - 0.6) < 0.001)
        #expect(Self.run(&fades, frames: 7).calls.isEmpty)
        let ends = Self.run(&fades, frames: 1)
        #expect(ends.shown == [Self.object])
        #expect(ends.calls == [8])
        // The first call ends by its own time limit, and changes nothing.
        let late = Self.run(&fades, frames: 32)
        #expect(late == ObjectFades.Ends(shown: [], gone: [], calls: [7]))
    }

    @Test func aSecondCallInTheSameDirectionJoinsTheFade() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        _ = Self.run(&fades, frames: 10)
        fades.start(Self.object, fadesIn: false, from: 1, call: 8)
        #expect(Self.run(&fades, frames: 11).calls == [7, 8])
    }

    @Test func anActorsFadeWithNothingLeftStartsAgain() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 0, call: nil)
        fades.jumpToStart(Self.object)
        #expect(Self.faded(fades) == 0)
        fades.start(Self.object, fadesIn: true, from: 0, call: nil)
        fades.jumpToStart(Self.object)
        #expect(Self.faded(fades) == 1)
        fades.cancel(Self.object)
        fades.jumpToStart(Self.object)
        #expect(fades.isEmpty)
    }

    /// The cell build without the object comes later than the end of the fade.
    @Test func aGoneObjectStaysHiddenUntilItsModelIsGone() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: nil)
        _ = Self.run(&fades, frames: 21)
        _ = Self.run(&fades, frames: 5)
        #expect(Self.faded(fades) == 1)
        _ = Self.run(&fades, frames: 1, drawing: .noModel)
        #expect(fades.isEmpty)
    }

    @Test func aHeldObjectIsShownUntilTheTimeLimit() {
        var fades = ObjectFades()
        fades.hold(Self.object)
        #expect(Self.run(&fades, frames: 48) == ObjectFades.Ends())
        #expect(Self.faded(fades) == 0)
        #expect(Self.run(&fades, frames: 4).gone == [Self.object])
    }

    private static func runLight(
        _ fades: inout ObjectFades, frames: Int, seconds: Float = 1 / 60,
        drawing: ObjectFades.Drawing = .noModel, light: ObjectFades.Light = .steady
    ) -> ObjectFades.Ends {
        var all = ObjectFades.Ends()
        for _ in 0 ..< frames {
            let ends = fades.advance(by: seconds, drawing: { _ in drawing }, light: { _ in light })
            all.shown += ends.shown
            all.gone += ends.gone
            all.calls += ends.calls
        }
        return all
    }

    /// The table of the page: 0.27 s at 30 frames a second, 0.18 s at 60, and 0.12 s at 144.
    @Test(arguments: [(Float(30), 8), (60, 11), (144, 17)])
    func aLightFadesFasterAndFaster(rate: Float, frames: Int) {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        #expect(fades.brightness[Self.object] == 1)
        let before = Self.runLight(&fades, frames: frames - 1, seconds: 1 / rate)
        #expect(before == ObjectFades.Ends())
        #expect((fades.brightness[Self.object] ?? 0) > 0)
        #expect(Self.runLight(&fades, frames: 1, seconds: 1 / rate).calls == [7])
    }

    @Test func aDarkLightStaysDarkUntilItIsGone() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: nil)
        #expect(Self.runLight(&fades, frames: 11).gone == [Self.object])
        _ = Self.runLight(&fades, frames: 1, drawing: .building)
        #expect(fades.brightness[Self.object] == 0)
        _ = Self.runLight(&fades, frames: 1, light: .none)
        #expect(fades.brightness.isEmpty)
    }

    /// The light is dark after 0.2 s, but the 2 s fade of the model decides.
    @Test func aLightWithAModelEndsWithItsModel() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        #expect(Self.runLight(&fades, frames: 60, drawing: .inView) == ObjectFades.Ends())
        #expect(fades.brightness[Self.object] == 0)
        #expect(Self.runLight(&fades, frames: 61, drawing: .inView).calls == [7])
    }

    @Test func aSteadyLightStaysAtFullAndAnAnimatedOneGoesBackToItsRecord() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: true, from: 0, call: nil)
        #expect(fades.brightness[Self.object] == 0)
        #expect(Self.runLight(&fades, frames: 11).shown == [Self.object])
        #expect(fades.brightness[Self.object] == 1)
        _ = Self.runLight(&fades, frames: 1, light: .none)
        #expect(fades.isEmpty)

        fades.start(Self.object, fadesIn: true, from: 0, call: nil)
        _ = Self.runLight(&fades, frames: 11, light: .animated)
        #expect(fades.brightness.isEmpty)
    }

    @Test func disableStartsALightAtFullAndEnableGoesOnFromItsAmount() throws {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: true, from: 0, call: nil)
        _ = Self.runLight(&fades, frames: 5)
        fades.start(Self.object, fadesIn: false, from: 1, call: nil)
        #expect(fades.brightness[Self.object] == 1)
        _ = Self.runLight(&fades, frames: 5)
        let amount = try #require(fades.brightness[Self.object])
        #expect(abs(amount - 0.75) < 0.001)
        fades.start(Self.object, fadesIn: true, from: 0, call: nil)
        #expect(fades.brightness[Self.object] == amount)
    }

    @Test func aFadeWaitsForTheBuildOfItsCell() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: true, from: 0, call: 7)
        #expect(Self.runLight(&fades, frames: 60, drawing: .building) == ObjectFades.Ends())
        #expect(fades.brightness[Self.object] == 0)
        #expect(Self.runLight(&fades, frames: 11).calls == [7])
    }

    @Test func anObjectWithNothingToFadeEndsAtTheNextStep() {
        var fades = ObjectFades()
        fades.start(Self.object, fadesIn: false, from: 1, call: 7)
        #expect(Self.runLight(&fades, frames: 1, light: .none).calls == [7])
    }
}
