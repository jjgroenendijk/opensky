import Foundation
import OpenSkyActorsInterface
public import OpenSkyAgentControl
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLoading
import OpenSkyMenusInterface
import OpenSkyObjectAnimation
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySaveInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `AgentScreensAdapter` reads from the session.
@MainActor
public protocol AgentScreensHost: AnyObject, SendableMetatype {
    var hud: any HUDPort { get }
    var loadingScreens: any LoadingScreenPort { get }
    var loadingWorld: any LoadingScreenWorldPort { get }
    var mapMenu: any MapMenuPort { get }
    var mapWorld: any MapWorldPort { get }
    var menuRouter: any MenuRouterPort { get }
    var menuScreens: any MenuScreensPort { get }
    var movies: any MoviePlayerPort { get }
    var renderer: (any RendererPort)? { get }
    var titleSequence: any TitleSequencePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `AgentWorldAdapter`, over its own narrow host.
public struct AgentScreensAdapter {
    let hub: AgentHub
    let game: any AgentScreensHost
}

extension AgentScreensAdapter {
    /// Only the map reads the wheel.
    var scrollsMap: Bool {
        game.mapMenu.mode != nil
    }

    /// The open world map takes a look as a turn of its camera; false without it.
    func turnsMap(yaw: Float, pitch: Float) -> Bool {
        guard game.mapMenu.camera != nil else { return false }
        game.mapMenu.turn(yaw: yaw, pitch: -pitch)
        return true
    }

    public func scrollMenu(steps: Float) throws(AgentFailure) -> AgentJSON {
        guard game.mapMenu.mode != nil else {
            throw AgentFailure(.notFound, "no open menu reads the mouse wheel now")
        }
        game.mapMenu.zoom(steps: steps, gamepad: false)
        return ["steps": .init(steps)]
    }

    /// The Tween menu: the highlighted entry, whether Skills reads "LEVEL UP", and
    /// whether its close animation runs.
    var tweenState: AgentJSON {
        let tween = game.menuScreens.tween
        return [
            "open": .bool(tween.isOpen), "highlighted": .init(tween.highlighted.map { "\($0)" }),
            "levelUp": .bool(tween.showsLevelUp), "closing": .bool(tween.isClosing),
            "result": .string(tween.lastResult)
        ]
    }

    /// The opening titles: shown, loaded, and the clip asked for last.
    var titlesState: AgentJSON {
        let titles = game.titleSequence
        return [
            "shown": .bool(titles.isShown), "loaded": .bool(titles.isLoaded),
            "sequence": .init(titles.lastSequence)
        ]
    }

    /// The Bink movie on screen, and how the last one ended.
    public var binkState: AgentJSON {
        let readout = game.movies.readout
        let outcome: AgentJSON = switch readout.lastOutcome {
        case .finished: "finished"
        case .skipped: "skipped"
        case let .failed(reason): .string("failed: \(reason)")
        case nil: .null
        }
        let frame: AgentJSON = readout.frame.map { AgentJSON($0) } ?? .null
        let frameCount: AgentJSON = readout.frameCount.map { AgentJSON($0) } ?? .null
        return .object([
            "file": AgentJSON(readout.fileName), "loading": .bool(readout.loading),
            "frame": frame, "frameCount": frameCount,
            "interruptible": .bool(readout.interruptible), "lastOutcome": outcome
        ])
    }

    /// The menu movie's focused clip, its frame label, the clip a click would reach and
    /// the clip on top under the cursor, controllers, and button-art platform.
    var movieFocusState: AgentJSON {
        guard let runtime = game.renderer?.swfRuntime else { return .null }
        let focus = runtime.focusTarget
        return [
            "focus": .init(focus?.targetPath),
            "pointerTarget": .init(runtime.pointerTarget?.targetPath),
            "pointerTop": .init(runtime.topMostEntity()?.targetPath),
            "focusLabel": .init(focus.flatMap(runtime.currentFrameLabel(of:))),
            "controllers": .init(runtime.controllerCount),
            "platform": .number(runtime.inputPlatform)
        ]
    }

    /// The gamepads the movies see, and the last gameplay event one pressed.
    var gamepadState: AgentJSON {
        let gamepads = game.menuRouter.gamepads
        return ["count": .init(gamepads.count), "lastUserEvent": .init(gamepads.lastUserEvent)]
    }

    /// `debug gamepad`: the reported gamepads change at once; presses arrive next frame.
    func driveGamepad(count: Int?, press: [String]) throws(AgentFailure) -> AgentJSON {
        let gamepads = game.menuRouter.gamepads
        var buttons: Set<GamepadButton> = []
        for name in press {
            guard let button = Self.gamepadButtons[name] else {
                throw AgentFailure(.invalidArgument, "unknown gamepad button: \(name)")
            }
            buttons.insert(button)
        }
        if let count {
            gamepads.simulatedCount = count
        }
        gamepads.simulatedPress.formUnion(buttons)
        return ["simulated": .init(gamepads.simulatedCount), "pressed": .init(buttons.count)]
    }

    private static let gamepadButtons: [String: GamepadButton] = [
        "a": .a, "b": .b, "x": .x, "y": .y,
        "up": .dpadUp, "down": .dpadDown, "left": .dpadLeft, "right": .dpadRight,
        "lb": .leftShoulder, "rb": .rightShoulder, "lt": .leftTrigger, "rt": .rightTrigger,
        "l3": .leftThumb, "r3": .rightThumb, "start": .start, "back": .back
    ]

    /// The loading screen: whether it covers, which screen, and its movie.
    var loadingState: AgentJSON {
        let loading = game.loadingScreens
        let session = loading.session
        return [
            "covering": .bool(loading.isCovering),
            "waiting": .bool(loading.isWaitingForDestination),
            "screen": .init(session?.screen?.record.editorID),
            "cameraPath": .init(session?.screen?.record.cameraPath),
            "turn": .number(Double(session?.turnDegrees ?? 0)),
            "fieldOfView": .number(Double(session?.fieldOfView ?? 0)),
            "movieLoaded": .bool(game.loadingWorld.isMovieLoaded),
            "shown": .init(loading.shownCount)
        ]
    }

    /// The map's mode, selection, last result, and the custom marker on the map and compass.
    var mapState: AgentJSON {
        let snapshot = game.mapMenu.snapshot
        let compass = game.hud.playerSetMarker.map { AgentJSON.array([.init($0.x), .init($0.y)]) }
        return [
            "mode": .init(game.mapMenu.mode?.rawValue), "selected": .init(snapshot.selected),
            "lastResult": .init(snapshot.lastResult), "playerMarker": .init(snapshot.playerMarker),
            "compassPlayerMarker": compass ?? .null,
            "hidesDistantWater": .bool(game.gameSession?.mapHidesDistantWater == true),
            "showsWorldMapSky": .bool(game.gameSession?.showsWorldMapSky == true),
            "cloudModel": .init(game.renderer?.worldMapClouds?.path),
            "cloudsLoaded": .bool(game.renderer?.worldMapClouds?.isLoaded == true),
            "cloudSeconds": .number(game.renderer?.worldMapCloudSeconds ?? 0),
            "lodWorld": .init(game.streamer.worldMapLODWorld),
            "lodBlocks": game.streamer.worldMapLODBlockCount
                .map { .number(Double($0)) } ?? .null,
            "focus": game.mapMenu.camera.map { .array([.init($0.focus.x), .init($0.focus.y)]) }
                ?? .null,
            "worldView": game.mapMenu.camera.map { view in
                [
                    "height": .init(view.height), "ground": .init(view.ground),
                    "zoom": .init(view.zoomLevel), "yaw": .init(view.yaw),
                    "pitch": .init(view.pitch)
                ]
            } ?? .null,
            "localView": game.mapMenu.localCamera.map { view in
                [
                    "centre": .array([.init(view.centre.x), .init(view.centre.y)]),
                    "width": .init(view.width), "zoom": .init(view.zoom),
                    "northDegrees": .init(MatrixMath.degrees(fromRadians: view.north)),
                    "doors": .array(game.mapMenu.snapshot.localDoors.map { .string($0) })
                ]
            } ?? .null
        ]
    }

    var hudState: AgentJSON {
        [
            "loaded": .bool(game.hud.isLoaded), "cartMode": .bool(game.hud.isCartMode),
            "underTitle": .bool(game.hud.isUnderTitle),
            "helpMessage": .init(game.hud.shownHelpMessage),
            "modes": .array(game.hud.shownModes.map { .string($0.rawValue) }),
            "activatePrompt": .init(game.hud.effectivePrompt),
            "activateLocked": .bool(game.hud.isActivateLocked),
            "alert": .bool(game.hud.shownAlert),
            "sneakEye": game.hud.shownSneakEye.map { .init($0) } ?? .null,
            "compassMarkers": .array(game.hud.shownCompassMarkers.map(Self.marker)),
            "floatingMarkers": .array(game.hud.shownFloatingMarkers.map { marker in
                [
                    "x": .init(marker.stagePoint.x), "y": .init(marker.stagePoint.y),
                    "alpha": .init(marker.opacityPercent), "isDoor": .bool(marker.isDoor)
                ]
            }),
            "notifications": .array(game.hud.shownNotifications.map { .string($0) }),
            "bigNotices": .array(game.hud.shownBigNotices.map { notice in
                .string("\(notice.title) | \(notice.status)")
            })
        ]
    }

    private static func marker(_ marker: HUDCompassMarker) -> AgentJSON {
        let (kind, icon): (String, UInt8?) = switch marker.kind {
        case let .location(icon): ("location", icon)
        case let .undiscovered(icon): ("undiscovered", icon)
        case .quest: ("quest", nil)
        case .questDoor: ("questDoor", nil)
        case .enemy: ("enemy", nil)
        case .playerSet: ("playerSet", nil)
        }
        return [
            "kind": .string(kind), "icon": icon.map { .init(Int($0)) } ?? .null,
            "heading": .init(marker.headingDegrees), "alpha": .init(marker.opacityPercent),
            "scale": .init(marker.scalePercent)
        ]
    }

    /// The marker is found by its map name; the map's refusals do not apply.
    func fastTravel(to name: String) throws(AgentFailure) -> AgentJSON {
        let wanted = name.lowercased()
        guard let site = game.mapWorld.mapMarkerSites().first(where: {
            $0.name.lowercased() == wanted
        }) else {
            throw AgentFailure(.notFound, "no map marker named \(name)")
        }
        guard game.mapWorld.travel(to: site, isFromMap: true) else { throw hub.notReady() }
        return ["marker": .string(site.name), "loading": loadingState]
    }
}
