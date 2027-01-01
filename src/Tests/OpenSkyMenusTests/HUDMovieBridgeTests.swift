// Vanilla HUD bridge coverage over a synthetic runtime. No game movie or
// extracted asset is used; the named display object and its entry points are
// installed in code.

@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import simd
import Testing

final class HUDCallLog: @unchecked Sendable {
    private(set) var order: [String] = []
    private(set) var calls: [String: [[AS2Value]]] = [:]

    func append(_ name: String, arguments: [AS2Value]) {
        order.append(name)
        calls[name, default: []].append(arguments)
    }
}

struct HUDHarness {
    let runtime: SWFMovieRuntime
    let target: SWFDisplayObject
    let log: HUDCallLog
}

struct HUDMovieBridgeTests {
    private static let entryPoints = [
        "InitExtensions",
        "SetCrosshairEnabled",
        "SetCrosshairTarget",
        "SetHealthMeterPercent",
        "SetMagickaMeterPercent",
        "SetStaminaMeterPercent",
        "SetCompassMarkers",
        "SetCompassAngle",
        "ShowElements"
    ]

    static func makeRuntime() throws -> HUDHarness {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFDisplayFixture.showFrameTag
        ])
        let target = SWFDisplayObject(content: .clip(nil))
        target.name = "HUDMovieBaseInstance"
        runtime.root.addChild(target, atDepth: 1)
        target.object.define(.integer(11), for: "CompassMarkerLocations")
        let log = HUDCallLog()
        for name in entryPoints {
            AS2Runtime.method(runtime.runtime, on: target.object, name: name) { context in
                log.append(name, arguments: context.arguments)
                return .undefined
            }
        }
        return HUDHarness(runtime: runtime, target: target, log: log)
    }

    @Test func initializationPublishesCrosshairMetersCompassAndEmptyPrompt() throws {
        let harness = try Self.makeRuntime()
        try HUDMovieBridge.validate(runtime: harness.runtime)
        HUDMovieBridge.initialize(
            runtime: harness.runtime,
            meters: HUDMeterValues(health: 0.75, magicka: 0.5, stamina: 0.25),
            headingDegrees: -90
        )

        #expect(harness.log.order.first == "InitExtensions")
        #expect(harness.log.calls["InitExtensions"]?.count == 1)
        #expect(harness.log.calls["SetCrosshairEnabled"]?.first == [.boolean(true)])
        #expect(harness.log.calls["SetHealthMeterPercent"]?.first == [
            .number(75), .boolean(true)
        ])
        #expect(harness.log.calls["SetMagickaMeterPercent"]?.first == [
            .number(50), .boolean(true)
        ])
        #expect(harness.log.calls["SetStaminaMeterPercent"]?.first == [
            .number(25), .boolean(true)
        ])
        #expect(harness.log.calls["SetCompassAngle"]?.first == [
            .number(270), .number(270), .boolean(true)
        ])
        #expect(harness.log.calls["SetCrosshairTarget"]?.first?.first == .boolean(false))
    }

    @Test func aModeIsPushedAndPoppedByItsMovieName() throws {
        let harness = try Self.makeRuntime()
        HUDMovieBridge.showElements(.cart, true, runtime: harness.runtime)
        HUDMovieBridge.showElements(.warHorse, false, runtime: harness.runtime)
        #expect(harness.log.calls["ShowElements"] == [
            [.string("CartMode"), .boolean(true)], [.string("WarHorseMode"), .boolean(false)]
        ])
    }

    @Test func validationRejectsAMovieWithoutTheHUDEntryPoints() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFDisplayFixture.showFrameTag
        ])
        #expect(throws: HUDMovieError.missingDisplayObject(HUDMovieBridge.targetPath)) {
            try HUDMovieBridge.validate(runtime: runtime)
        }
    }

    @Test func compassMarkersUseTheObservedFlatFourValueContract() throws {
        let harness = try Self.makeRuntime()
        HUDMovieBridge.setCompassMarkers(
            [
                HUDCompassMarker(
                    headingDegrees: -45,
                    opacityPercent: 80,
                    kind: .location(icon: 3),
                    scalePercent: 125
                )
            ],
            runtime: harness.runtime
        )
        HUDMovieBridge.setCompassHeading(450, runtime: harness.runtime)

        let array = try #require(
            harness.target.object.ownProperty("CompassTargetDataA")?.value.objectValue
        )
        #expect(array.arrayLength == 4)
        #expect(array.element(at: 0) == .number(315))
        #expect(array.element(at: 1) == .number(80))
        #expect(array.element(at: 2) == .number(14))
        #expect(array.element(at: 3) == .number(125))
        #expect(harness.log.calls["SetCompassMarkers"]?.count == 1)
        #expect(harness.log.calls["SetCompassAngle"]?.first == [
            .number(90), .number(90), .boolean(true)
        ])
    }

    @Test func elementVisibilityUsesObservedEntryPointsAndMeterClips() throws {
        let harness = try Self.makeRuntime()
        for name in ["Health", "Magica", "Stamina"] {
            let meter = SWFDisplayObject(content: .clip(nil))
            meter.name = name
            let depth = UInt16(harness.target.children.count + 1)
            harness.target.addChild(meter, atDepth: depth)
        }
        let rollover = SWFDisplayObject(content: .editText(1))
        rollover.name = "RolloverInfoInstance"
        harness.target.addChild(rollover, atDepth: 10)
        let subtitles = SWFDisplayObject(content: .clip(nil))
        subtitles.name = "SubtitleTextHolder"
        harness.target.addChild(subtitles, atDepth: 11)
        let grayBar = SWFDisplayObject(content: .clip(nil))
        grayBar.name = "GrayBarInstance"
        harness.target.addChild(grayBar, atDepth: 12)

        HUDMovieBridge.setCrosshairEnabled(false, runtime: harness.runtime)
        HUDMovieBridge.setCompassHeading(
            90,
            visible: false,
            runtime: harness.runtime
        )
        HUDMovieBridge.setMetersEnabled(false, runtime: harness.runtime)
        HUDMovieBridge.setAuthoredPlaceholderTextEnabled(false, runtime: harness.runtime)

        #expect(harness.log.calls["SetCrosshairEnabled"]?.last == [.boolean(false)])
        #expect(harness.log.calls["SetCompassAngle"]?.last == [
            .number(90), .number(90), .boolean(false)
        ])
        for name in ["Health", "Magica", "Stamina"] {
            #expect(harness.target.child(named: name)?.isVisible == false)
        }
        #expect(!rollover.isVisible)
        #expect(!subtitles.isVisible)
        #expect(!grayBar.isVisible)

        HUDMovieBridge.setAuthoredPlaceholderTextEnabled(true, runtime: harness.runtime)
        #expect(rollover.isVisible)
        #expect(subtitles.isVisible)
        #expect(grayBar.isVisible)

        HUDMovieBridge.setItemInfoVisible(false, runtime: harness.runtime)
        #expect(!rollover.isVisible && !grayBar.isVisible)
        #expect(subtitles.isVisible, "the item info leaves the subtitles alone")
    }

    @Test func activationPromptMapsToTheVanillaTenArgumentCall() throws {
        let harness = try Self.makeRuntime()
        HUDMovieBridge.setActivationPrompt("Open Test Door", runtime: harness.runtime)
        let arguments = try #require(harness.log.calls["SetCrosshairTarget"]?.first)

        #expect(arguments.count == 10)
        #expect(arguments[0] == .boolean(true))
        #expect(arguments[1] == .string("Open Test Door"))
        #expect(arguments[2] == .boolean(true))
        #expect(arguments[5] == .boolean(true))
        #expect(arguments[6 ..< 10].allSatisfy { $0 == .undefined }, "a door has no weight")
    }

    @Test func anItemSendsItsWeightValueAndStat() throws {
        let harness = try Self.makeRuntime()
        HUDMovieBridge.setActivationPrompt(
            "Take\nIron Sword",
            item: HUDTargetItem(
                weight: 9, value: 25, stat: HUDItemStat(value: 7, label: "DAMAGE")
            ),
            runtime: harness.runtime
        )
        let arguments = try #require(harness.log.calls["SetCrosshairTarget"]?.first)
        #expect(Array(arguments[6...]) == [
            .number(9), .number(25), .number(7), .string("DAMAGE")
        ])
    }

    @Test func theActivateKeyIsSentByNameOrCleared() throws {
        let harness = try Self.makeRuntime()
        AS2Runtime.method(
            harness.runtime.runtime, on: harness.target.object, name: "RefreshActivateButtonArt"
        ) { context in
            harness.log.append("RefreshActivateButtonArt", arguments: context.arguments)
            return .undefined
        }
        HUDMovieBridge.setActivateKey("E", runtime: harness.runtime)
        HUDMovieBridge.setActivateKey(nil, runtime: harness.runtime)
        #expect(harness.log.calls["RefreshActivateButtonArt"] == [[.string("E")], [.undefined]])
    }

    @Test func aLoadDoorLineShowsWithItsFlagAndClearsWithout() throws {
        let harness = try Self.makeRuntime()
        AS2Runtime.method(
            harness.runtime.runtime, on: harness.target.object, name: "SetLoadDoorInfo"
        ) { context in
            harness.log.append("SetLoadDoorInfo", arguments: context.arguments)
            return .undefined
        }

        HUDMovieBridge.setLoadDoorLine("To Skyrim", runtime: harness.runtime)
        HUDMovieBridge.setLoadDoorLine(nil, runtime: harness.runtime)

        #expect(harness.log.calls["SetLoadDoorInfo"] == [
            [.boolean(true), .string("To Skyrim")], [.boolean(false), .string("")]
        ])
    }

    // MARK: - Subtitles

    /// The holder and its field, in the shape `swf action-run --movie
    /// hudmenu.swf --tree-depth 3` measured off the vanilla movie.
    private func addSubtitleField(to harness: HUDHarness) -> SWFDisplayObject {
        let holder = SWFDisplayObject(content: .clip(nil))
        holder.name = "SubtitleTextHolder"
        harness.target.addChild(holder, atDepth: 9)
        let field = SWFDisplayObject(content: .clip(nil))
        field.name = "textField"
        holder.addChild(field, atDepth: 1)
        return holder
    }

    @Test @MainActor
    func showingASubtitleWritesTheFieldAndRevealsTheHolder() throws {
        let harness = try Self.makeRuntime()
        _ = addSubtitleField(to: harness)
        HUDMovieBridge.setSubtitleText(
            "Some may call this junk.", runtime: harness.runtime
        )
        #expect(
            HUDMovieBridge.subtitleText(runtime: harness.runtime)
                == "Some may call this junk."
        )
        // The holder carries authored art around the text, so it is hidden
        // rather than only blanked when there is no line.
        #expect(HUDMovieBridge.isSubtitleVisible(runtime: harness.runtime))
    }

    @Test @MainActor
    func clearingASubtitleHidesTheHolder() throws {
        let harness = try Self.makeRuntime()
        _ = addSubtitleField(to: harness)
        HUDMovieBridge.setSubtitleText("A line.", runtime: harness.runtime)
        HUDMovieBridge.clearSubtitleText(runtime: harness.runtime)
        #expect(HUDMovieBridge.subtitleText(runtime: harness.runtime)?.isEmpty == true)
        #expect(!HUDMovieBridge.isSubtitleVisible(runtime: harness.runtime))
    }

    @Test @MainActor
    func anEmptyLineIsTheSameAsNoLine() throws {
        let harness = try Self.makeRuntime()
        _ = addSubtitleField(to: harness)
        HUDMovieBridge.setSubtitleText("", runtime: harness.runtime)
        #expect(!HUDMovieBridge.isSubtitleVisible(runtime: harness.runtime))
    }

    @Test @MainActor
    func aMovieWithNoSubtitleFieldRecordsItRatherThanCrashing() throws {
        let harness = try Self.makeRuntime()
        HUDMovieBridge.setSubtitleText("A line.", runtime: harness.runtime)
        #expect(HUDMovieBridge.subtitleText(runtime: harness.runtime) == nil)
        #expect(!HUDMovieBridge.isSubtitleVisible(runtime: harness.runtime))
        // The AS2 scope rule: an unreachable name is an accounted no-op, so the
        // readout can report it.
        #expect(
            harness.runtime.tally.missingNames[HUDMovieBridge.subtitleTextPath] != nil
        )
    }
}
