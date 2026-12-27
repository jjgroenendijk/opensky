import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyDiagnostics
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
public import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AgentFrameReadoutAdapter` reads from the session.
@MainActor
public protocol AgentFrameReadoutHost: AnyObject, SendableMetatype {
    var gameSession: (any GameSessionPort)? { get }
    var menuWorld: any MenuWorldPort { get }
    var renderControls: any WorldRenderControlsPort { get }
    var renderer: (any RendererPort)? { get }
    var runtimeState: any RuntimeStatePort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
    var worldLoadReport: WorldLoadReport? { get }
    var sessionStartTiming: SessionStartTiming { get }
}

/// Part of `AgentWorldAdapter`, over its own narrow host.
public struct AgentFrameReadoutAdapter {
    public let hub: AgentHub
    public let game: any AgentFrameReadoutHost
}

extension AgentFrameReadoutAdapter {
    public func loadState() -> AgentJSON {
        AgentLoadReadout.state(report: game.worldLoadReport, session: game.sessionStartTiming)
    }

    public func globalState(_ editorID: String) throws(AgentFailure) -> AgentJSON {
        guard let global = game.runtimeState.runtimeStateGlobal(editorID: editorID) else {
            throw AgentFailure(.notFound, "no global '\(editorID)'")
        }
        return [
            "id": .string(global.editorID), "value": .init(global.currentValue),
            "default": .init(global.defaultValue), "overridden": .bool(global.isOverridden)
        ]
    }

    /// The answer to `openskycli game state stats`: each journal stat counted so far,
    /// by name, and the names the "Favorite" stats show. A stat never counted is left out.
    public func statsState() -> AgentJSON {
        let stats = game.worldState.miscStats
        let values = stats.values.filter { $0.value != 0 }
        return [
            "stats": .object(values.mapValues { AgentJSON(Int($0)) }),
            "favorites": .object(game.menuWorld.journalFavorites(stats).mapValues(AgentJSON.string))
        ]
    }

    public func timeState() -> AgentJSON {
        let clock = game.runtimeState.runtimeStateClock
        return [
            "hour": .init(clock.hourOfDay), "day": .init(clock.day),
            "month": .string(clock.monthName),
            "year": .init(clock.year), "daysPassed": .init(clock.daysPassed),
            "timescale": .init(clock.timescale), "simulation": hub.agentTimeline.json,
            "sky": AgentSkyReadout(game: game).skyState()
        ]
    }

    /// Each cloud layer index the weather moves: its drift speed and texture offset.
    public static func cloudState(
        velocities: [SIMD2<Float>], drift: CloudDrift, drawnLayers: Int
    ) -> AgentJSON {
        let moving = velocities.indices.filter { velocities[$0] != .zero }
        return [
            "drawnLayers": .init(drawnLayers),
            "layers": .array(moving.map { layer in
                [
                    "layer": .init(layer), "velocity": .init(velocities[layer]),
                    "offset": .init(drift.offset(layer: layer))
                ]
            })
        ]
    }

    public func frameState() -> AgentJSON {
        let stats = game.renderControls.frameStatsSnapshot
        return [
            "timeline": hub.agentTimeline.json,
            "fps": .number(stats.fps), "frameMS": .number(stats.frameMS),
            "maxFrameMS": .number(stats.maxFrameMS),
            "skippedFrames": .init(game.gameSession?.renderer.skippedFrames ?? 0),
            "sceneSwaps": .init(game.gameSession?.renderer.scene.swapCount ?? 0),
            "posedRagdolls": .init(game.gameSession?.renderer.scene.ragdollPoses.count ?? 0),
            "gpuMS": stats.gpuMS.map(AgentJSON.number) ?? .null,
            "memoryMB": MemoryFootprint.physFootprintMB().map(AgentJSON.number) ?? .null,
            "interpolation": interpolationState(),
            "upscale": Self.upscaleState(game.renderControls.renderPerformanceSnapshot?.upscaling),
            "terrainLOD": terrainLODState(),
            "largeReferences": .init(game.streamer.largeReferenceCount),
            "fullLODReferences": .init(game.streamer.fullLODReferenceCount),
            "generatedTerrainBlocks": .init(game.streamer.generatedTerrainBlockCount),
            "hiddenLargeReferenceLOD": .init(game.streamer.hiddenLargeReferenceSegments),
            "coverage": coverageState(),
            "screenFade": render.screenFadeState(),
            "imageSpaceModifiers": game.gameSession.map(\.imageSpace.modifiers.agentJSON) ?? .null,
            "postEffects": render.postEffectState(),
            "lighting": render.lightingState(),
            "projectileVisuals": render.projectileVisualState(),
            "soundMix": render.soundMixState(),
            "treeWind": render.treeWindState(),
            "complexScene": game.gameSession.map { .bool($0.isSceneComplex) } ?? .null,
            "waterFlow": render.waterFlowState(),
            "precipitation": render.precipitationState(),
            "gpuMemory": gpuMemoryState(),
            "updateBands": updateBandState()
        ]
    }

    /// Particle systems per update band, and the grass near lists built last frame.
    private func updateBandState() -> AgentJSON {
        guard let renderer = game.gameSession?.renderer else { return .null }
        return [
            "particles": .object(renderer.particleBandCounts.mapValues { AgentJSON($0) }),
            "grassListsRebuilt": .init(renderer.grassNearListRebuilds)
        ]
    }

    /// The full cells, the waiting cells, and the ring, with how near to the player a
    /// wanted cell still shows LOD.
    private func coverageState() -> AgentJSON {
        let coverage = game.streamer.coverageReadout
        func cell(_ cell: CellCoordinate) -> AgentJSON {
            [.init(Int(cell.x)), .init(Int(cell.y))]
        }
        func cells(_ set: Set<CellCoordinate>) -> AgentJSON {
            .array(set.sorted { ($0.x, $0.y) < ($1.x, $1.y) }.map(cell))
        }
        let camera = game.gameSession?.renderer.camera
        let playerCell = camera.map { CellCoordinate(containing: $0.walkFeetPosition ?? $0.eye) }
        let nearest = playerCell.flatMap(coverage.nearestMissing(from:))
        return [
            "center": cell(coverage.center),
            "drawn": cells(coverage.drawnCells),
            "waiting": cells(coverage.waitingCells),
            "ringCenter": coverage.ringCenter.map(cell) ?? .null,
            "ringBuilding": .bool(coverage.ringBuilding),
            "ringSwaps": .init(coverage.ringSwaps),
            "lodVisibilityCell": coverage.lodVisibilityCell.map(cell) ?? .null,
            "distantLODBlocks": .init(coverage.distantLODBlocks),
            "lodVisibilityOff": .init(coverage.lodVisibilityOff?.rawValue),
            "nearestLODRing": nearest.map { AgentJSON($0) } ?? .null
        ]
    }

    /// Walks the residency set, so a read can take 100 ms in a large world.
    private func gpuMemoryState() -> AgentJSON {
        guard let renderer = game.gameSession?.renderer else { return .null }
        let usage = renderer.gpuMemoryUsage()
        let cached = game.streamer.cachedAssetCounts
        let mebibyte = Double(1 << 20)
        return [
            "totalMB": .number(Double(usage.totalBytes) / mebibyte),
            "renderTargetMB": .number(Double(usage.renderTargetBytes) / mebibyte),
            "textureMB": .number(Double(usage.textureBytes) / mebibyte),
            "bufferMB": .number(Double(usage.bufferBytes) / mebibyte),
            "residentCount": .init(usage.residentCount),
            "retiredEntries": .init(renderer.retired.count),
            "streamedTextures": .init(usage.streamedTextures),
            "streamedReservedMB": .number(Double(usage.streamedReservedBytes) / mebibyte),
            "streamedUsedMB": .number(Double(usage.streamedUsedBytes) / mebibyte),
            "cachedTextures": cached.map { .init($0.textures) } ?? .null,
            "cachedModels": cached.map { .init($0.models) } ?? .null
        ]
    }

    /// The `Game.FadeOutGame` fader: its colour, how much it covers, and whether it moves.
    private func terrainLODState() -> AgentJSON {
        guard let curve = game.renderControls.terrainLODBrightness else { return .null }
        return [
            "brighteningGain": .init(curve.gain),
            "brighteningExponent": .init(curve.exponent),
            "darkeningFactor": .init(curve.typicalFactor)
        ]
    }

    /// The temporal path and why its history started over, so a still-image check can
    /// tell a reset from flicker.
    public static func upscaleState(_ status: UpscaleStatus?) -> AgentJSON {
        guard let status else { return .null }
        let method = switch (status.inputSize, status.outputSize, status.upscaler) {
        case (nil, _, _), (_, nil, _): "off"
        case (_, _, .temporal): "temporal"
        case (_, _, .spatial): "spatial"
        }
        var causes: [String: AgentJSON] = [:]
        for cause in UpscaleResetCause.allCases {
            causes[cause.rawValue] = .init(status.historyResetCauses[cause] ?? 0)
        }
        return [
            "method": .string(method),
            "inputSize": status.inputSize.map { .string("\($0.x) x \($0.y)") } ?? .null,
            "outputSize": status.outputSize.map { .string("\($0.x) x \($0.y)") } ?? .null,
            "historyResets": .init(status.historyResets),
            "historyResetCauses": .object(causes)
        ]
    }

    private func interpolationState() -> AgentJSON {
        guard let status = game.renderControls.renderPerformanceSnapshot?.frameInterpolation
        else { return .null }
        return [
            "enabled": .bool(status.enabled), "running": .bool(status.isRunning),
            "shownFPS": .number(status.shownFPS),
            "builtFrames": .init(status.interpolatedFrames),
            "presentLatencyMS": status.presentLatencyMS.map(AgentJSON.number) ?? .null,
            "frameGapMS": status.pacing.map { .number($0.averageGapMS) } ?? .null,
            "longestFrameGapMS": status.pacing.map { .number($0.longestGapMS) } ?? .null,
            "hitches": status.pacing.map { .init($0.hitches) } ?? .null
        ]
    }

    /// The weathers the frame draws, with their weights, so a fade that has not
    /// finished shows next to the reported weather.
    public func weatherReport(_ weather: (any WeatherSystemPort)?) -> [String: AgentJSON] {
        guard let weather else { return ["weather": .null, "weatherBlend": .null] }
        let blend = AgentJSON.array(weather.blendedWeathers.map { entry in
            [
                "weather": weather.store.weather(entry.weather)?.editorID.map(AgentJSON.string)
                    ?? .formID(entry.weather.rawValue),
                "weight": .init(entry.weight)
            ]
        })
        return ["weather": .init(weather.currentWeatherEditorID), "weatherBlend": blend]
    }
}

extension AgentFrameReadoutAdapter {
    private var render: AgentRenderAdapter {
        AgentRenderAdapter(hub: hub, game: hub.hosts)
    }
}

/// The sun path, the moons, and the aurora this frame draws.
@MainActor
struct AgentSkyReadout {
    let game: any AgentFrameReadoutHost

    /// The sun path, the moons, and the aurora this frame draws; null without weather.
    func skyState() -> AgentJSON {
        guard let sky = game.gameSession?.celestialSky else { return .null }
        let drawn = game.renderer?.skyCelestial?.drawnObjectCount
        let clouds: AgentJSON = if let skyClouds = game.renderer?.skyClouds {
            AgentFrameReadoutAdapter.cloudState(
                velocities: game.gameSession?.currentResolvedWeather?.cloudVelocities ?? [],
                drift: skyClouds.drift, drawnLayers: skyClouds.drawnLayerCount
            )
        } else {
            .null
        }
        return [
            "mode": game.gameSession.map { .string($0.skyMode.rawValue) } ?? .null,
            "worldMapSky": .bool(game.gameSession?.showsWorldMapSky == true),
            "sunDirection": .init(sky.sunDirection), "lightDirection": .init(sky.lightDirection),
            "sunAlpha": .init(sky.sunAlpha),
            "sunVisibility": .init(game.renderer?.skyCelestial?.sunVisibility.value ?? 0),
            "sunGlare": .init(sky.weatherGlare),
            "starsAngleDegrees": .init(MatrixMath.degrees(fromRadians: sky.starsAngle)),
            "moonGlare": game.gameSession?.currentResolvedWeather
                .map { .init($0.moonGlare) } ?? .null,
            "moons": .array(sky.moons.map { moon in
                [
                    "moon": .string(moon.moon.rawValue), "phase": .string(moon.phase.textureSuffix),
                    "direction": .init(moon.direction), "alpha": .init(moon.alpha),
                    "pathDegrees": .init(moon.pathDegrees)
                ]
            }),
            "auroras": .array(sky.auroras.map { aurora in
                ["model": .string(aurora.model), "alpha": .init(aurora.alpha)]
            }),
            "drawnObjects": drawn.map { .init($0) } ?? .null,
            "clouds": clouds
        ]
    }
}
