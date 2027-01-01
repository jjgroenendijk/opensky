// Map marker discovery, the map camera, fog, quest targets, and fast travel.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import Testing

@MainActor
final class FakeMapWorld: MapMenuWorld, MenuInputConsumer {
    var playerPosition: SIMD3<Float>? = SIMD3(0, 0, 0)
    var playerCell: CellSceneLocation? = .exterior(CellCoordinate(x: 0, y: 0))
    var sites: [MapMarkerSite]
    let mapSettings = MenuMapSettings.vanilla
    var worldMapLimits: WorldMapLimits? = WorldMapLimits(
        minimum: SIMD2(-100_000, -100_000), maximum: SIMD2(100_000, 100_000),
        minHeight: 50000, maxHeight: 80000, initialPitch: 50
    )
    var localMapFog = LocalMapFogState()
    var localMapNorth: Float = 0
    var localMapDoors: [LocalMapDoor] = []
    var localMapLook: LocalMapLook?
    var fastTravelContext = FastTravelContext()
    var questTargets: [QuestTargetMarker] = []
    var view: (eye: SIMD3<Float>, lookAt: SIMD3<Float>)?
    var viewWidth: Float?
    /// The land height everywhere on the map.
    var land: Float?
    let mapLook = MapLook()
    let mapFieldOfView: Float = .pi / 2
    var fades: [String] = []
    /// True holds the action of a fade to black until a test runs `waitingForBlack`.
    var holdsFades = false
    var waitingForBlack: (@MainActor () -> Void)?
    var localMapBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    var notifications: [String] = []
    var notices: [WorldNotice] = []
    var stats: [String] = []
    var discoveryMusic: [UInt8] = []
    var shownMarkers: [QuestCompassTarget] = []
    var travelled: [String] = []
    var travelledFromMap: [Bool] = []
    var mapWorldspaceName: String? = "Tamriel"
    var exteriorWorldspace: String? = "Tamriel"
    var lastExteriorPlace: LastExteriorPlace?
    var mapPlayerPosition: SIMD3<Float>? = SIMD3(0, 0, 0)
    var playerSetMarker: PlayerSetMapMarker?
    let playerMarkerTexts = GameSettingTexts<PlayerMarkerText>.vanilla
    let clearedText = "Cleared"
    var localMapTitle = LocalMapTitle(name: "Embershard Mine", isCleared: true)
    /// Each question asked, with the answer it waits for.
    var questions: [AskedQuestion] = []
    var compassPlayerMarker: SIMD3<Float>?

    init(sites: [MapMarkerSite]) {
        self.sites = sites
    }

    var menuInputConsumer: (any MenuInputConsumer)? {
        self
    }

    func handleMenuInput(_ event: MenuInputEvent) {}

    func setLocalMapLook(_ look: LocalMapLook?) {
        localMapLook = look
    }

    func mapMarkerSites() -> [MapMarkerSite] {
        sites
    }

    func playerMarkerSites() -> [MapMarkerSite] {
        exteriorWorldspace == nil ? [] : sites
    }

    func isMarkerEnabled(_ key: ReferenceKey) -> Bool {
        true
    }

    var mapMarkerWorldspaces = [
        MapWorldspaceChoice(
            formID: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x3C),
            name: "Tamriel"
        )
    ]

    func mapMarkerSites(in worldspace: ResolvedFormID) -> [MapMarkerSite] {
        worldspace.objectID == 0x3C ? sites : []
    }

    func storeMarkerState(_ state: MapMarkerState, for key: ReferenceKey) {
        if let index = sites.firstIndex(where: { $0.key == key }) {
            sites[index].state = state
        }
    }

    func mapLandHeight(at point: SIMD2<Float>) -> Float? {
        land
    }

    func setMapView(eye: SIMD3<Float>, lookAt: SIMD3<Float>, orthographicWidth: Float?) {
        view = (eye, lookAt)
        viewWidth = orthographicWidth
    }

    /// The exterior worldspace at each cloud load, and whether the next load succeeds.
    var cloudLoads: [String?] = []
    var canLoadClouds = true

    func loadMapClouds() -> Bool {
        guard canLoadClouds else { return false }
        cloudLoads.append(exteriorWorldspace)
        return true
    }

    func clearMapView() {
        view = nil
    }

    func showNotification(_ text: String) {
        notifications.append(text)
    }

    func showWorldNotice(_ notice: WorldNotice) {
        notices.append(notice)
    }

    func incrementStat(_ name: String) {
        stats.append(name)
    }

    func playDiscoveryMusic(markerType: UInt8) {
        discoveryMusic.append(markerType)
    }

    func showQuestMarkers(_ targets: [QuestCompassTarget]) {
        shownMarkers = targets
    }

    func travel(to marker: MapMarkerSite, isFromMap: Bool) -> Bool {
        travelled.append(marker.name)
        travelledFromMap.append(isFromMap)
        return true
    }

    func refusalText(_ refusal: FastTravelRefusal) -> String {
        refusal.rawValue
    }

    func ask(_ text: String, buttons: [String], answer: @escaping (Int) -> Void) {
        questions.append(AskedQuestion(text: text, buttons: buttons, answer: answer))
    }

    func showPlayerSetMarker(_ position: SIMD3<Float>?) {
        compassPlayerMarker = position
    }

    var compassLocations: [CompassLocation] = []
    func showCompassLocations(_ locations: [CompassLocation]) {
        compassLocations = locations
    }
}

struct AskedQuestion {
    let text: String
    let buttons: [String]
    let answer: (Int) -> Void
}

struct MapMenuCoordinatorTests {
    private static func key(_ id: UInt32) -> ReferenceKey {
        ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: id))
    }

    private static let hidden = MapMarkerState(
        isVisible: false,
        isDiscovered: false,
        canTravelTo: false
    )

    static func site(_ id: UInt32, _ name: String, at x: Float) -> MapMarkerSite {
        MapMarkerSite(key: key(id), name: name, position: SIMD3(x, 0, 0), state: hidden)
    }

    @Test @MainActor
    func walkingCloseDiscoversOnceWithFog() {
        let world = FakeMapWorld(sites: [
            Self.site(1, "Riverwood", at: 900),
            Self.site(2, "Whiterun", at: 5000)
        ])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        #expect(world.notices == [.locationDiscovered(name: "Riverwood")])
        #expect(world.stats == ["Locations Discovered"])
        #expect(world.sites[0].state.canTravelTo)
        #expect(!world.sites[1].state.isVisible)
        let home = LocalMapFogUnit(cell: .exterior(CellCoordinate(x: 0, y: 0)))
        #expect(world.localMapFog.seenCount(home) > 0)
        #expect(!world.compassLocations.isEmpty)
        menu.tick()
        #expect(world.notices.count == 1, "no repeat before the player moves")
    }

    @Test @MainActor
    func aNamedDiscoveryPlaysItsMarkerTypesMusicAndANamelessOneIsQuiet() {
        let town = MapMarkerSite(
            key: Self.key(1), name: "Riverwood", position: .zero, state: Self.hidden, iconType: 2
        )
        let nameless = MapMarkerSite(
            key: Self.key(2), name: "", position: .zero, state: Self.hidden, iconType: 7
        )
        let world = FakeMapWorld(sites: [town, nameless])
        MapMenuCoordinator(menuMode: MenuModeController(), world: world).tick()
        #expect(world.discoveryMusic == [2])
        #expect(world.notices == [.locationDiscovered(name: "Riverwood")])
        #expect(world.sites[1].state.isDiscovered)
    }

    @Test @MainActor
    func theInspectorRevealsDiscoversAndHidesOneMarker() {
        let world = FakeMapWorld(sites: [
            Self.site(1, "Riverwood", at: 900),
            Self.site(2, "Whiterun", at: 5000)
        ])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.inspectMarker(offset: -1)
        menu.apply(.reveal)
        #expect(world.sites[1].state == MapMarkerAction.reveal.state)
        #expect(world.sites[0].state == Self.hidden, "only the inspected marker changes")
        menu.apply(.discover)
        #expect(world.sites[1].state.canTravelTo)
        #expect(menu.snapshot
            .inspectedMarker == "Whiterun (Tamriel, 2 of 2): shown, discovered, travel")
        menu.apply(.hide)
        #expect(world.sites[1].state == Self.hidden)
        menu.inspectWorldspace(offset: 1)
        #expect(menu.snapshot.inspectedMarker?.hasPrefix("Riverwood") == true)
    }

    @Test @MainActor
    func revealAllOpensEveryMarkerAndResetFogForgetsSquares() {
        let world = FakeMapWorld(sites: [
            Self.site(1, "Riverwood", at: 900),
            Self.site(2, "Whiterun", at: 5000)
        ])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        menu.revealAll()
        #expect(world.sites.allSatisfy { $0.state.isVisible && $0.state.canTravelTo })
        #expect(menu.snapshot.lastResult == "Markers revealed: 1")
        menu.resetFog()
        #expect(world.localMapFog.squares.isEmpty)
    }

    @Test @MainActor
    func scriptsAddMarkersWithOrWithoutTravel() {
        let world = FakeMapWorld(sites: [Self.site(1, "Bleak Falls", at: 90000)])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.addToMap(Self.key(1), allowFastTravel: false)
        #expect(menu.isVisible(Self.key(1)))
        #expect(!world.sites[0].state.canTravelTo)
        menu.addToMap(Self.key(1), allowFastTravel: true)
        #expect(world.sites[0].state.canTravelTo)
    }

    @Test @MainActor
    func worldMapOpensTheCameraAndTravelsToTheNearestMarker() {
        let world = FakeMapWorld(sites: [Self.site(1, "Riverwood", at: 900)])
        let menuMode = MenuModeController()
        let menu = MapMenuCoordinator(menuMode: menuMode, world: world)
        menu.tick()
        #expect(menu.open())
        #expect(menuMode.topMenu == MapMenuCoordinator.identifier)
        #expect((world.view?.eye.z ?? 0) >= 50000)
        #expect(menu.snapshot.selected == "Riverwood")
        menu.advanceView(now: 1)
        menu.zoom(steps: 100, gamepad: false)
        menu.advanceView(now: 1.1)
        #expect(menu.snapshot.cameraHeight == 50000, "zoom clamps at the minimum height")
        menu.route(.button(.accept))
        #expect(world.travelled == ["Riverwood"])
        #expect(!menu.isOpen)
        #expect(world.view == nil)
    }

    @Test @MainActor
    func refusalKeepsTheMenuOpenAndNamesTheReason() {
        let world = FakeMapWorld(sites: [Self.site(1, "Riverwood", at: 900)])
        world.fastTravelContext.hostilesNear = true
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        menu.open()
        menu.travelToSelected()
        #expect(menu.isOpen)
        #expect(menu.lastResult == "sNoFastTravelHostileActorsNear")
        menu.fastTravelEnabled = false
        world.fastTravelContext.hostilesNear = false
        menu.travelToSelected()
        #expect(menu.lastResult == "sNoFastTravelScriptBlock")
    }

    @Test
    func questTargetsFollowHoldersAndStopAtTheDepth() {
        let request = QuestTargetRequest(
            quest: FormID(0x10), text: "Get the claw", aliasID: 3,
            conditionsPass: true
        )
        let claw = Self.key(5)
        let chest = Self.key(6)
        let markers = QuestTargetResolver.resolve(
            [request],
            alias: { _, _ in claw },
            place: { key in
                key == claw ? .heldBy(chest) : .placed(position: SIMD3(1, 2, 3), cell: nil)
            }
        )
        #expect(markers.first?.anchor == chest)
        #expect(markers.first?.position == SIMD3(1, 2, 3))
        let loop = QuestTargetResolver.resolve(
            [request], alias: { _, _ in claw }, place: { _ in .heldBy(claw) }
        )
        #expect(loop.isEmpty)
    }

    /// The compass gets the tracked targets every few frames, and "Show on map"
    /// opens the world map centred on the named objective's target.
    @Test @MainActor
    func trackedTargetsReachTheCompassAndCentreTheMap() {
        let world = FakeMapWorld(sites: [])
        world.questTargets = [QuestTargetMarker(
            quest: FormID(0x10), objective: 20, text: "Find the claw",
            anchor: Self.key(5), position: SIMD3(4000, -2000, 0)
        )]
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        for _ in 0 ..< MapMenuCoordinator.questMarkerFrames {
            menu.tick()
        }
        #expect(world.shownMarkers == [QuestCompassTarget(
            reference: world.questTargets[0].anchor, position: SIMD3(4000, -2000, 0)
        )])
        #expect(!menu.showQuestTarget(quest: FormID(0x10), objective: 10))
        #expect(menu.showQuestTarget(quest: FormID(0x10), objective: 20))
        #expect(menu.camera?.focus == SIMD2(4000, -2000))
        #expect(menu.snapshot.questTargets == ["Find the claw at 4000, -2000"])
    }

    @Test
    func carryingMoreThanTheCapacityRefuses() {
        #expect(FastTravelRule.isOverencumbered(carried: 300.5, capacity: 300))
        #expect(!FastTravelRule.isOverencumbered(carried: 300, capacity: 300))
        #expect(!FastTravelRule.isOverencumbered(carried: 999, capacity: nil))
        #expect(FastTravelRefusal.takingHealthDamage.rawValue == "sFastTravelNoTravelHealthDamage")
    }

    /// Each refusal is checked in the game's order; the first that holds is shown.
    @Test
    func refusalsComeInTheGamesOrder() {
        var context = FastTravelContext()
        var shown: [FastTravelRefusal?] = [FastTravelRule.refusal(context)]
        let steps: [(inout FastTravelContext) -> Void] = [
            { $0.locationForbidsFastTravel = true },
            { $0.inAir = true },
            { $0.enabledByScripts = false },
            { $0.takingHealthDamage = true },
            { $0.overencumbered = true },
            { $0.alarmed = true },
            { $0.hostilesNear = true },
            { $0.destinationCanTravelTo = false }
        ]
        for step in steps {
            step(&context)
            shown.append(FastTravelRule.refusal(context))
        }
        #expect(shown == [
            nil, .noFastTravelHere, .inAir, .scriptBlock, .takingHealthDamage, .overencumbered,
            .alarm, .hostileActorsNear, .undiscovered
        ])
    }

    @Test
    func aDragonFliesOnlyWithinItsWorldspace() {
        var context = FastTravelContext()
        context.ridingDragon = true
        #expect(FastTravelRule.refusal(context) == nil)
        context.destinationInOtherWorldspace = true
        #expect(FastTravelRule.refusal(context) == .dragonCannotFly)
        context.ridingDragon = false
        #expect(FastTravelRule.refusal(context) == nil)
        context.destinationInOtherWorldspace = false
        context.ridingDragon = true
        context.dragonCannotFly = true
        #expect(FastTravelRule.refusal(context) == .dragonCannotFly)
    }

    /// The weight never holds a rider, and hostiles and an alarm hold no dragon rider.
    @Test
    func aMountLiftsSomeRefusals() {
        var context = FastTravelContext()
        context.overencumbered = true
        context.ridingHorse = true
        #expect(FastTravelRule.refusal(context) == nil)
        context.alarmed = true
        #expect(FastTravelRule.refusal(context) == .alarm)
        context.hostilesNear = true
        context.ridingHorse = false
        context.ridingDragon = true
        #expect(FastTravelRule.refusal(context) == nil)
    }

    @Test
    func fastTravelTimeGrowsWithDistance() {
        let near = FastTravelRule.gameSeconds(
            distance: 1000,
            walkSpeed: 100,
            speedMultiplier: 1,
            timeScale: 20
        )
        let far = FastTravelRule.gameSeconds(
            distance: 2000,
            walkSpeed: 100,
            speedMultiplier: 1,
            timeScale: 20
        )
        #expect(near == 200)
        #expect(far == 400)
        #expect(FastTravelRule.gameSeconds(
            distance: 1,
            walkSpeed: 0,
            speedMultiplier: 1,
            timeScale: 1
        ) == 0)
    }
}

@MainActor
extension MapMenuCoordinatorTests {
    /// `Game.FastTravel` does not ask whether the dragon can fly.
    @Test
    func aScriptTakesADragonThatCannotFly() {
        let world = FakeMapWorld(sites: [Self.site(1, "Riverwood", at: 900)])
        world.fastTravelContext.ridingDragon = true
        world.fastTravelContext.dragonCannotFly = true
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        menu.open()
        menu.travelToSelected()
        #expect(world.travelled.isEmpty)
        menu.travelToSelected(byScript: true)
        #expect(world.travelledFromMap == [false])
    }

    @Test func theLocalMapZoomsByTheGameSpeedsAndHandsTheFogToTheRenderer() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        world.playerCell = .interior(FormID(0x138C))
        world.localMapBounds = (SIMD3(-10000, -10000, 0), SIMD3(10000, 10000, 500))
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open()
        #expect(world.localMapLook?.fog?.columns == LocalMapFogMesh.interiorVertices)
        let start = menu.localCamera?.zoom ?? 0
        menu.zoom(steps: 1, gamepad: false)
        #expect(abs((menu.localCamera?.zoom ?? 0) - start - 0.1) < 1e-5)
        menu.zoom(steps: -1, gamepad: true)
        #expect(abs((menu.localCamera?.zoom ?? 0) - start - 0.07) < 1e-5)
        menu.close()
        #expect(world.localMapLook == nil)
    }

    @Test func fogIsRevealedIndoorsOnlyWhenTheSnappedSquareChanges() {
        let world = FakeMapWorld(sites: [])
        world.exteriorWorldspace = nil
        world.playerCell = .interior(FormID(0x138C))
        world.playerPosition = SIMD3(3000, 3000, 0)
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        let block = LocalMapFogUnit(cell: .interior(FormID(0x138C)), block: .zero)
        #expect(world.localMapFog.seenCount(block) > 0)
        world.localMapFog = LocalMapFogState()
        world.playerPosition = SIMD3(3010, 3010, 0)
        menu.tick()
        #expect(world.localMapFog.squares.isEmpty, "same square: no check")
    }
}

extension FakeMapWorld {
    func fadeOverlayToBlack(length: Float, then action: (@MainActor () -> Void)?) {
        fades.append("out \(length)")
        guard holdsFades else {
            action?()
            return
        }
        waitingForBlack = action
    }

    func fadeOverlayFromBlack(hold: Float, length: Float) {
        fades.append("in \(hold) \(length)")
    }

    func cutFadeOverlayToBlack() {
        fades.append("cut")
    }
}

@MainActor
extension MapMenuCoordinatorTests {
    /// A script can show a marker while the player stands still, and indoors no place shows.
    @Test func theCompassPlacesFollowTheMarkersStateAndEmptyIndoors() {
        let world = FakeMapWorld(sites: [Self.site(1, "Whiterun", at: 5000)])
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.tick()
        #expect(world.compassLocations.map(\.isTravelTarget) == [false])
        menu.addToMap(Self.key(1), allowFastTravel: true)
        for _ in 0 ..< MapMenuCoordinator.questMarkerFrames {
            menu.tick()
        }
        #expect(world.compassLocations.map(\.isTravelTarget) == [true])
        world.exteriorWorldspace = nil
        menu.tick()
        #expect(world.compassLocations.isEmpty)
    }

    @Test func theMapFadesInOnOpenAndClosesOnceTheOverlayIsBlack() {
        let world = FakeMapWorld(sites: [])
        world.holdsFades = true
        let menu = MapMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open(.world))
        #expect(world.fades == ["cut", "in 0.225 0.525"])
        menu.route(.button(.cancel))
        #expect(world.fades.last == "out 0.375")
        #expect(menu.isOpen, "the map stays until the overlay is black")
        menu.route(.button(.cancel))
        #expect(world.fades.count == 3, "a second cancel waits for the first")
        world.waitingForBlack?()
        #expect(!menu.isOpen)
        #expect(world.fades.last == "in 0.0 0.5625")
    }
}
