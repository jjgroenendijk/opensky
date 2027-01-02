// What one finger on each kind of menu sends.

@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct TouchMenuGestureTests {
    private static let view = SIMD2<Float>(1000, 500)
    private static let left = SIMD2<Float>(200, 250)
    private static let right = SIMD2<Float>(800, 250)

    private static func gesture(
        _ style: TouchMenuStyle, at start: SIMD2<Float> = left
    ) -> TouchMenuGesture {
        TouchMenuGesture(style: style, start: start, viewSize: view)
    }

    private static func click(_ place: SIMD2<Float>) -> [TouchMenuAction] {
        [.pointer(.moved, place), .pointer(.pressed, place), .pointer(.released, place)]
    }

    @Test(arguments: [TouchMenuStyle.list, .sliders, .map])
    func aTapMovesTheCursorAndClicks(style: TouchMenuStyle) {
        var gesture = Self.gesture(style)
        #expect(gesture.begin().isEmpty)
        #expect(gesture.move(to: Self.left + SIMD2(4, 4)).isEmpty)
        #expect(!gesture.isDragging)
        #expect(gesture.end(previousTap: nil) == Self.click(Self.left))
    }

    @Test func anItemListSelectsFirstAndUsesAtTheSecondTap() {
        var first = Self.gesture(.items)
        #expect(first.end(previousTap: nil) == [.pointer(.moved, Self.left)])
        var second = Self.gesture(.items)
        #expect(second.end(previousTap: Self.left + SIMD2(5, 5)) == Self.click(Self.left))
        var elsewhere = Self.gesture(.items)
        #expect(elsewhere.end(previousTap: Self.right) == [.pointer(.moved, Self.left)])
    }

    @Test func aDragUpStepsDownTheListAndIsNoTap() {
        var gesture = Self.gesture(.list)
        #expect(gesture.move(to: Self.left - SIMD2(0, 12)).isEmpty)
        let actions = gesture.move(to: Self.left - SIMD2(0, 12 + 2 * TouchMenuGesture.listStep))
        let step: [TouchMenuAction] = [.input(.move(.down)), .input(.release(.down))]
        #expect(actions == step + step)
        #expect(gesture.isDragging)
        #expect(gesture.end(previousTap: nil).isEmpty)
    }

    @Test func shortMovesOfADragAddUpToAStep() {
        var gesture = Self.gesture(.list)
        var steps = 0
        for part in 1 ... 20 {
            steps += gesture.move(to: Self.left + SIMD2(0, Float(part) * 5)).count / 2
        }
        #expect(steps == 2)
    }

    @Test func aDragOnAnItemListScrollsTheListUnderTheFinger() {
        var gesture = Self.gesture(.items)
        #expect(gesture.move(to: Self.left + SIMD2(0, 12)).first == .pointer(.moved, Self.left))
        #expect(
            gesture.move(to: Self.left + SIMD2(0, 12 + 34)).last
                == .scroll(34 * TouchMenuGesture.scrollRate)
        )
    }

    @Test(arguments: [TouchMenuStyle.items, .sliders])
    func aDragOnTheModelHoldsTheButton(style: TouchMenuStyle) {
        var gesture = Self.gesture(style, at: Self.right)
        let start = gesture.move(to: Self.right + SIMD2(0, 12))
        #expect(start.prefix(2) == [.pointer(.moved, Self.right), .pointer(.pressed, Self.right)])
        let end = Self.right + SIMD2(20, 12)
        #expect(
            gesture.move(to: end)
                == [.input(.pointer(deltaX: 20, deltaY: 0)), .pointer(.moved, end)]
        )
        #expect(gesture.end(previousTap: nil) == [.pointer(.released, end)])
    }

    @Test func aMapDragIsAShareOfTheView() {
        var gesture = Self.gesture(.map)
        _ = gesture.move(to: Self.left + SIMD2(12, 0))
        #expect(
            gesture.move(to: Self.left + SIMD2(112, 50)) == [.panMap(SIMD2(0.1, 0.1))]
        )
    }

    @Test func theLockTakesSidewaysMovesOnly() {
        var gesture = Self.gesture(.lock)
        _ = gesture.move(to: Self.left + SIMD2(12, 0))
        #expect(
            gesture.move(to: Self.left + SIMD2(20, 30))
                == [.input(.pointer(deltaX: 8, deltaY: 0))]
        )
        var tap = Self.gesture(.lock)
        #expect(tap.end(previousTap: nil).isEmpty)
    }

    @Test func aLoadingScreenHoldsFromTheStart() {
        var gesture = Self.gesture(.hold)
        #expect(gesture.begin() == [.pointer(.pressed, Self.left)])
        #expect(gesture.end(previousTap: nil) == [.pointer(.released, Self.left)])
    }

    @Test func aTapSkipsAFilm() {
        var gesture = Self.gesture(.film)
        #expect(gesture.end(previousTap: nil) == [.input(.activate)])
    }

    @Test func aPinchZoomsAndATwistTurns() {
        var pinch = TouchPinch(SIMD2(0, 0), SIMD2(100, 0))
        let apart = pinch.move(SIMD2(0, 0), SIMD2(200, 0))
        #expect(abs(apart.zoom - TouchPinch.stepsPerDoubling) < 0.001)
        #expect(abs(apart.turn) < 0.001)
        let twist = pinch.move(SIMD2(0, 0), SIMD2(0, 200))
        #expect(abs(twist.zoom) < 0.001)
        #expect(abs(twist.turn + 90) < 0.001)
    }

    @Test func fingersOnOnePlaceDoNotZoom() {
        var pinch = TouchPinch(.zero, .zero)
        #expect(pinch.move(.zero, SIMD2(50, 0)).zoom == 0)
    }
}
