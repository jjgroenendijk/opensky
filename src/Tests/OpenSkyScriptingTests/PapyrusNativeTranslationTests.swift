// The translation natives through the bridge: the live pose scripts read, the events in order,
// what other calls do to a running move, and the one store write at the end.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct PapyrusNativeTranslationTests {
    private static let moverID: UInt32 = 0x2000
    private static let moverKey = ReferenceKey.plugin(
        name: PapyrusWorldFixture.pluginName, objectID: moverID
    )

    private let session: PapyrusWorldFixture.Session
    private let registry: PapyrusNativeRegistry

    init() throws {
        let mover = try PapyrusWorldFixture.referenceEntry(
            objectID: Self.moverID, scripts: [VMADFixture.Script("Mover", properties: [])]
        )
        session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("Mover", events: [
                ("OnTranslationAlmostComplete", PapyrusWorldFixture.probeBody(note: "almost")),
                ("OnTranslationComplete", PapyrusWorldFixture.probeBody(note: "complete")),
                ("OnTranslationFailed", PapyrusWorldFixture.probeBody(note: "failed"))
            ])],
            entries: [mover]
        )
        PapyrusWorldFixture.drain(session.world)
        registry = PapyrusWorldFixture.registry(for: session)
    }

    @discardableResult
    private func call(_ name: String, _ numbers: [Float] = []) -> PapyrusNativeResult {
        registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", name,
            receiver: session.world.objectHandle(for: Self.moverKey),
            arguments: numbers.map { .float($0) }
        ))
    }

    private func translate(toX x: Float, angleZ: Float = 0) -> PapyrusNativeResult {
        call("TranslateTo", [x, 0, 0, 0, 0, angleZ, 100])
    }

    private func advance(_ seconds: Float) {
        session.bridge.scriptedMoves.advanceTranslations(by: seconds)
        PapyrusWorldFixture.drain(session.world)
    }

    private func number(_ name: String) -> Float? {
        guard case let .returned(.float(value)) = call(name) else { return nil }
        return value
    }

    private func isNear(_ value: Float?, _ expected: Float) -> Bool {
        value.map { abs($0 - expected) < 0.001 } ?? false
    }

    private var storedTransform: ReferenceTransformOverride? {
        session.worldState.component(ReferenceTransformOverride.self, for: Self.moverKey)
    }

    /// One update of a 100 unit a second move ends within a tenth of its step.
    private func isAbout(_ value: Float?, _ expected: Float) -> Bool {
        value.map { abs($0 - expected) <= abs(expected) * 0.1 + 0.001 } ?? false
    }

    @Test func scriptsReadTheLivePoseAndTheStoreGetsOnlyTheEnd() {
        #expect(translate(toX: 100, angleZ: 90) == .returned(.none))
        advance(0.5)
        #expect(isAbout(number("GetPositionX"), 50))
        #expect(isAbout(number("GetAngleZ"), 45))
        #expect(storedTransform == nil)
        #expect(session.dispatch.notes.isEmpty)

        advance(1)
        #expect(storedTransform?.position == SIMD3(100, 0, 0))
        #expect(session.bridge.runState.translations.isEmpty)
        #expect(session.dispatch.notes == ["almost", "complete"])
    }

    @Test func aNewRequestReplacesTheRunningMoveWithNoEvent() {
        _ = translate(toX: 100)
        advance(0.25)
        _ = translate(toX: -100)
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes.isEmpty)
        advance(0.5)
        #expect((number("GetPositionX") ?? 0) < 0)
    }

    @Test func stopLeavesTheReferenceWhereItIsAndFailsTheMove() {
        _ = translate(toX: 100)
        advance(0.25)
        let place = number("GetPositionX")
        call("StopTranslation")
        advance(1)
        #expect(storedTransform?.position.x == place)
        #expect(session.dispatch.notes == ["failed"])
        call("StopTranslation")
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["failed"])
    }

    @Test func aPlacedOrTurnedReferenceGoesBackToItsPath() {
        call("TranslateTo", [100, 0, 0, 0, 0, 0, 100, 30])
        advance(0.25)
        call("SetPosition", [5, 500, 5])
        call("SetAngle", [0, 0, 90])
        #expect(isNear(number("GetAngleZ"), 90))
        advance(0.25)
        #expect(isNear(number("GetPositionY"), 0))
        #expect(isNear(number("GetAngleZ"), 82.5))
        #expect(session.dispatch.notes.isEmpty)
    }

    @Test func aMoveWithoutThreeDFailsAndLeavesNothingRunning() {
        session.worldState.set(ReferenceEnableState(isEnabled: false), for: Self.moverKey)
        #expect(PapyrusWorldFixture.isInvalidArguments(translate(toX: 100)))
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["failed"])
        #expect(session.bridge.runState.translations.isEmpty)
    }

    @Test func aDisabledReferenceGoesOnUnseen() {
        _ = translate(toX: 100)
        advance(0.25)
        session.worldState.set(ReferenceEnableState(isEnabled: false), for: Self.moverKey)
        #expect(PapyrusWorldFixture.isInvalidArguments(translate(toX: -100)))
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["failed"])
        advance(2)
        #expect(session.dispatch.notes == ["failed", "almost", "complete"])
    }

    @Test func anyOtherFailureRemovesTheRunningMove() {
        _ = translate(toX: 100)
        advance(0.25)
        #expect(PapyrusWorldFixture.isInvalidArguments(
            call("TranslateTo", [.nan, 0, 0, 0, 0, 0, 100])
        ))
        PapyrusWorldFixture.drain(session.world)
        #expect(session.dispatch.notes == ["failed"])
        #expect(session.bridge.runState.translations.isEmpty)
    }

    @Test func aSplineLeavesTheStraightLine() {
        #expect(call("SplineTranslateTo", [100, 0, 0, 0, 0, 90, 300, 100]) == .returned(.none))
        advance(0.25)
        #expect((number("GetPositionY") ?? 0) > 10)
        advance(20)
        #expect(storedTransform?.position == SIMD3(100, 0, 0))
        #expect(isNear(number("GetAngleZ"), 90))
    }

    @Test func aStillSpeedCreeps() {
        #expect(call("TranslateTo", [1, 0, 0, 0, 0, 0, 0]) == .returned(.none))
        advance(1)
        #expect(isAbout(number("GetPositionX"), 0.05))
    }

    private func moveToNode(_ name: String) -> PapyrusNativeResult {
        let handle = session.world.objectHandle(for: Self.moverKey)
        return registry.invoke(PapyrusWorldFixture.methodCall(
            "ObjectReference", "SplineTranslateToRefNode", receiver: handle,
            arguments: [
                .object(handle), .string(name), .float(0), .float(100),
                .float(0)
            ]
        ))
    }

    @Test func aSplineGoesToTheNodeOfAReference() {
        let node = MatrixMath.placement(
            position: SIMD3(0, 40, 0), rotation: SIMD3(0, 0, 1), scale: 2
        )
        session.bridge.gameNatives.nodeTransform = { _, name, _ in
            name == "Top" ? .found(node) : .missing
        }
        #expect(PapyrusWorldFixture.isInvalidArguments(moveToNode("None")))
        #expect(moveToNode("Top") == .returned(.none))
        advance(5)
        #expect(storedTransform?.position == SIMD3(0, 40, 0))
        #expect(isNear(storedTransform?.rotation.z, 1))
        #expect(session.dispatch.notes == ["failed", "almost", "complete"])
    }

    @Test func aNodeOfALoadingModelStartsTheMoveLater() {
        var later: ((simd_float4x4?) -> PapyrusValue)?
        session.bridge.gameNatives.nodeTransform = { _, _, then in
            later = then
            return .loading(token: 7)
        }
        #expect(moveToNode("Top") == .suspended(.external(7)))
        #expect(session.bridge.runState.translations.isEmpty)
        _ = later?(MatrixMath.translation(SIMD3(0, 40, 0)))
        #expect(session.bridge.runState.translations.count == 1)
    }

    @Test func anEndedMoveIsDrawnAtItsEndUntilTheCellIsBuilt() {
        var isWaiting = true
        session.bridge.natives.session.awaitsRebuild = { _ in isWaiting }
        _ = translate(toX: 1)
        advance(1)
        #expect(session.bridge.runState.translations.isEmpty)
        advance(1)
        #expect(session.bridge.scriptedMoves.translationPoses[Self.moverKey]?.position.x == 1)
        isWaiting = false
        advance(1)
        #expect(session.bridge.scriptedMoves.translationPoses.isEmpty)
    }

    @Test func aLoadedGameDropsRunningMoves() {
        var published: [[ReferenceKey: ReferenceTransformOverride]] = []
        session.bridge.natives.session.publishTranslationPoses = { published.append($0) }
        _ = translate(toX: 100)
        session.bridge.scriptedMoves.clearTranslations()
        #expect(published.map(\.count) == [1, 0])
    }

    @Test func aSavedMoveGoesOnAfterALoad() {
        let bridge = session.bridge
        #expect(bridge.translate(Self.moverKey, to: SIMD3(100, 0, 0), speed: 100))
        advance(0.5)
        let saved = bridge.savedTranslations()
        let place = bridge.scriptedMoves.translationPoses[Self.moverKey]
        #expect(isAbout(place?.position.x, 50))
        bridge.restoreTranslations(saved)
        #expect(bridge.scriptedMoves.translationPoses[Self.moverKey] == place)
        #expect(bridge.savedTranslations() == saved)
    }

    @Test func aMoveForAnAbsentReferenceWaitsForItsCell() throws {
        let bridge = session.bridge
        let absent = ReferenceKey.plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x2001)
        #expect(!bridge.translate(absent, to: SIMD3(100, 0, 0), speed: 100))
        #expect(bridge.translate(Self.moverKey, to: SIMD3(100, 0, 0), speed: 100))
        let move = try #require(bridge.savedTranslations()[Self.moverKey])
        bridge.restoreTranslations([absent: move])
        #expect(bridge.scriptedMoves.translationPoses.isEmpty)
        #expect(bridge.savedTranslations() == [absent: move])
    }
}
