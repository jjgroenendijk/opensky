// The bridge plugin's state file, the command batches OpenSky writes, and the launch
// through SKSE's loader.

import Foundation
import OpenSkyAgentControl
@testable import OpenSkyReference
import Testing

struct ReferenceBridgeTests {
    /// `state.json` as the plugin writes it in an exterior cell.
    private let exterior = """
    {"version":1,"batch":"0001","mainMenu":false,"loading":false,\
    "position":[1000.5,-2000.25,300],"pitchDegrees":10,"headingDegrees":0,\
    "cellFormID":3456,"cell":"","interior":false,"grid":[4,-8],\
    "worldspace":"Tamriel","worldspaceFormID":60,"hour":13.5,"weatherFormID":1106412,\
    "worldFOV":97.11,"firstPersonFOV":90,"firstPerson":true}
    """

    private func decode(_ text: String) throws -> ReferenceBridgeState {
        try JSONDecoder().decode(ReferenceBridgeState.self, from: Data(text.utf8))
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(
                path: "ReferenceBridgeTests-\(UUID().uuidString)",
                directoryHint: .isDirectory
            )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func exteriorStateBecomesOpenSkysView() throws {
        let state = try decode(exterior)
        let view = try #require(state.view)
        #expect(view.feet == [1000.5, -2000.25, 300])
        #expect(view.yawDegrees == 90)
        #expect(view.pitchDegrees == -10)
        #expect(abs(view.fovYDegrees - 65) < 0.01)
        #expect(view.place == .exterior(worldspace: "Tamriel", grid: SIMD2(4, -8)))
        #expect(view.interiorFormID == nil)
        #expect(view.weatherFormID == 0x0010_E1EC)
        #expect(state.inWorld)
        #expect(state.isAt(.exterior(worldspace: "tamriel", grid: SIMD2(4, -8))))
        #expect(!state.isAt(.exterior(worldspace: "Tamriel", grid: SIMD2(4, -7))))
    }

    @Test func skyAndMusicDecode() throws {
        let state = try decode(String(exterior.dropLast()) + """
        ,"sky":{"mode":3,"weatherPercent":1,"windSpeed":0.2,"windAngle":1.5,\
        "sun":{"direction":[0,-0.5,0.866],"lightDirection":[0,0.5,-0.866],"hidden":false,\
        "glareScale":1,"look":{"colour":[1,1,1,1],"texture":"sun.dds","blend":0}},\
        "masser":{"direction":null,"hidden":true,"meshHidden":false,"shadowHidden":false,\
        "look":null},"secunda":null,\
        "clouds":[{"layer":0,"hidden":false,"alpha":0.5,"layerWords":[0,0.25],\
        "materialOffset":[null,1],"materialScale":[1,1],"look":null}]},\
        "music":{"current":{"editorID":"MUSExploreGeneral","formID":4096,"status":1,\
        "track":2,"priority":50},"queue":[]},\
        "location":{"editorID":"","formID":100935,"keywords":["LocTypeTown"],"parent":""},\
        "marker":{"found":true,"formID":96204,"type":2,"flags":3}}
        """)
        let sky = try #require(state.sky)
        #expect(sky.sun?.direction == [0, -0.5, 0.866])
        #expect(sky.masser?.hidden == true)
        #expect(sky.secunda == nil)
        #expect(sky.clouds.first?.materialOffset == [nil, 1])
        #expect(state.music?.current?.editorID == "MUSExploreGeneral")
        #expect(state.music?.queue.isEmpty == true)
        #expect(state.location?.keywords == ["LocTypeTown"])
        #expect(state.marker?.type == 2)
    }

    @Test func theLastImpactDecodes() throws {
        let state = try decode(String(exterior.dropLast()) + """
        ,"impact":{"parsed":true,"found":true,"played":false}}
        """)
        #expect(state.impact == ReferenceImpactState(parsed: true, found: true, played: false))
    }

    @Test func headingAndYawRoundTrip() {
        for yaw: Float in [-170, -90, 0, 45, 90, 180] {
            let view = ReferenceView(
                feet: .zero, yawDegrees: yaw, pitchDegrees: 0, fovYDegrees: 65, gameHour: 0,
                place: .interior(editorID: "A"), weatherFormID: nil, firstPerson: true
            )
            #expect(abs(ReferenceView.yaw(fromHeading: view.skyrimHeadingDegrees) - yaw) < 0.001)
        }
    }

    @Test func interiorKeepsTheCellFormIDForOpenSky() throws {
        let state = try decode("""
        {"version":1,"batch":"","mainMenu":false,"loading":false,"position":[1,2,3],\
        "pitchDegrees":0,"headingDegrees":90,"cellFormID":93147,"cell":"WhiterunBanneredMare",\
        "interior":true,"hour":8}
        """)
        let view = try #require(state.view)
        #expect(view.place == .interior(editorID: "WhiterunBanneredMare"))
        #expect(view.interiorFormID == 93147)
        #expect(view.yawDegrees == 0)
        #expect(view.fovYDegrees == ReferenceView.defaultFOVYDegrees)
        #expect(state.isAt(.interior(editorID: "whiterunbanneredmare")))
    }

    @Test func selectedReferenceDecodes() throws {
        let state = try decode("""
        {"version":1,"batch":"","mainMenu":false,"loading":false,\
        "selected":{"formID":641236,"loaded":true,"disabled":true}}
        """)
        #expect(state.selected == ReferenceSelection(
            formID: 0x0009_C8D4,
            loaded: true,
            disabled: true
        ))
        #expect(try decode(exterior).selected == nil)
    }

    @Test func askedSettingsDecodeAsSwitchesNumbersOrMissing() throws {
        let state = try decode("""
        {"version":1,"batch":"","mainMenu":false,"loading":false,\
        "settings":{"bSAOEnable:Display":true,"fGamma:Display":1.5,"bNone:Display":null}}
        """)
        #expect(state.settings?["bSAOEnable:Display"] == .some(.bool(true)))
        #expect(state.settings?["fGamma:Display"] == .some(.number(1.5)))
        #expect(state.settings?["bNone:Display"] == .some(nil))
        #expect(try decode(exterior).settings == nil)
    }

    @Test func mainMenuHasNoView() throws {
        let state = try decode(#"{"version":1,"batch":"","mainMenu":true,"loading":false}"#)
        #expect(state.view == nil)
        #expect(!state.inWorld)
    }

    @Test func standingNearTheFeetIgnoresHeight() throws {
        let state = try decode(exterior)
        #expect(state.stands(at: SIMD3(1010, -2000, 0)))
        #expect(!state.stands(at: SIMD3(1100, -2000, 300)))
    }

    @Test func anOpenMessageBoxNamesItsButtons() throws {
        let state = try decode("""
        {"version":1,"batch":"","mainMenu":false,"loading":false,\
        "dialog":{"text":"Enable Survival Mode?","buttons":["Yes","No"]}}
        """)
        let dialog = try #require(state.dialog)
        #expect(dialog.buttons == ["Yes", "No"])
        #expect(dialog.buttonIndex(of: "no") == 1)
        #expect(dialog.buttonIndex(of: " Yes ") == 0)
        #expect(dialog.buttonIndex(of: "1") == 1)
        #expect(dialog.buttonIndex(of: "2") == nil)
        #expect(dialog.buttonIndex(of: "Maybe") == nil)
    }

    @Test func playingScenesNameTheirPhaseAndActors() throws {
        let state = try decode("""
        {"version":1,"batch":"","mainMenu":false,"loading":false,"scenes":[\
        {"formID":661852,"phase":-1,"actors":[\
        {"alias":29,"referenceFormID":656849,"loaded":false,"disabled":false,"dead":false}]}]}
        """)
        let scene = try #require(state.scenes?.first)
        #expect(scene.formID == 0xA195C)
        #expect(scene.phase == -1)
        #expect(scene.actors.map(\.alias) == [29])
        #expect(scene.actors.first?.loaded == false)
    }

    @Test func sendWritesOneWholeBatchWithWindowsLineEnds() throws {
        let bridge = try ReferenceBridge(folder: temporaryFolder())
        let name = try bridge.send(["fov 80", "set gamehour to 12"])
        let files = try FileManager.default
            .contentsOfDirectory(atPath: bridge.commandsFolder.path())
        #expect(files == ["\(name).txt"])
        let text = try String(
            contentsOf: bridge.commandsFolder.appending(path: "\(name).txt"), encoding: .utf8
        )
        #expect(text == "fov 80\r\nset gamehour to 12\r\n")
    }

    /// The test plays the game: it answers the batch with a state in a cell.
    @Test func aNewGameRunsTheMenuCallThenWaitsForTheWorld() async throws {
        let bridge = try ReferenceBridge(folder: temporaryFolder())
        try Data(#"{"version":1,"batch":"","mainMenu":true,"loading":false}"#.utf8)
            .write(to: bridge.stateFile)
        let game = Task { try await bridge.startNewGame() }
        var sent = ""
        for _ in 0 ..< 200 where sent.isEmpty {
            try await Task.sleep(for: .milliseconds(50))
            let folder = bridge.commandsFolder.path(percentEncoded: false)
            guard FileManager.default.fileExists(atPath: folder) else { continue }
            let files = try FileManager.default.contentsOfDirectory(atPath: folder)
            guard let file = files.first(where: { $0.hasSuffix(".txt") }) else { continue }
            sent = try String(
                contentsOf: bridge.commandsFolder.appending(path: file), encoding: .utf8
            )
            let batch = String(file.dropLast(4))
            try Data(exterior.replacingOccurrences(of: "0001", with: batch).utf8)
                .write(to: bridge.stateFile)
        }
        let state = try await game.value
        let call = "menucall Main Menu|_root.MenuHolder.Menu_mc.FadeOutAndCall|StartNewGame"
        #expect(sent == call + "\r\n")
        #expect(state.inWorld)
    }

    @Test func laterBatchesSortAfterEarlierOnes() {
        let first = ReferenceBridge.batchName(at: Date(timeIntervalSince1970: 9))
        let second = ReferenceBridge.batchName(at: Date(timeIntervalSince1970: 10))
        #expect(first < second)
    }

    @Test func aStaleStateMeansNoGameRuns() throws {
        let bridge = try ReferenceBridge(folder: temporaryFolder())
        try Data(exterior.utf8).write(to: bridge.stateFile)
        let written = Date()
        #expect(bridge.state(now: written) != nil)
        #expect(bridge.state(now: written.addingTimeInterval(60)) == nil)
        bridge.reset()
        #expect(bridge.state(now: written) == nil)
    }

    @Test func missingPartsAreNamedInInstallOrder() {
        #expect(ReferenceBridgePart.missing(names: [], hasLoader: false)
            == [.scriptExtender, .addressLibrary, .plugin])
        let installed: Set = ["versionlib-1-7-104-0.bin", "openskybridge.dll"]
        #expect(ReferenceBridgePart.missing(names: installed, hasLoader: true).isEmpty)
    }

    @Test func theLoaderStartsTheGameWhenSKSEIsInstalled() {
        let prefix = ReferencePrefix(root: URL(filePath: "/p", directoryHint: .isDirectory))
        let wine = URL(filePath: "/p/wine")
        let plain = ReferenceLaunchPlan(
            prefix: prefix, wine: wine, baseEnvironment: [:], clientDownloaded: true
        )
        let extended = ReferenceLaunchPlan(
            prefix: prefix, wine: wine, baseEnvironment: [:], clientDownloaded: true,
            scriptExtender: true
        )
        #expect(plain.game.arguments.first?.hasSuffix(#"\SkyrimSE.exe"#) == true)
        #expect(extended.game.arguments.first?.hasSuffix(#"\skse64_loader.exe"#) == true)
        #expect(extended.gameEnvironment["SteamAppId"] == ReferencePrefix.appID)
    }
}
