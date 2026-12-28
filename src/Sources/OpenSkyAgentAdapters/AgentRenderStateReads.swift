import Foundation
import OpenSkyActorsInterface
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLoading
import OpenSkyMenusInterface
import OpenSkyObjectAnimation
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySaveInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// The lighting, post-effect, weather, sound, and effect readouts of `AgentRenderAdapter`.
struct AgentRenderStateReads {
    let game: any AgentRenderHost

    func lightingState() -> AgentJSON {
        guard let session = game.gameSession else { return .null }
        let renderer = session.renderer
        let grade = session.imageSpace.current
        var result: [String: AgentJSON] = [
            "eyeLuminance": renderer.eyeAdaptation.adaptedLuminance.map(AgentJSON.init) ?? .null,
            "exposure": .init(renderer.eyeAdaptation.exposure),
            "imageSpace": [
                "eyeAdaptSpeed": .init(grade.hdr.eyeAdaptSpeed),
                "eyeAdaptStrength": .init(grade.hdr.eyeAdaptStrength),
                "white": .init(grade.hdr.white),
                "saturation": .init(grade.saturation),
                "brightness": .init(grade.brightness),
                "contrast": .init(grade.contrast),
                "tint": .array(
                    [grade.tint.x, grade.tint.y, grade.tint.z, grade.tint.w]
                        .map(AgentJSON.init)
                )
            ]
        ]
        result["weather"] = session.currentResolvedWeather.map(weatherLightingState) ?? .null
        result["room"] = Self.roomState(session.sky.roomLighting, cell: renderer.scene.lighting)
        result["regionLights"] = .array(renderer.scene.pointLights.compactMap { light in
            light.emittanceRegion.map { region in
                let tint = light.regionTint(renderer.regionEmittance)
                return [
                    "region": AgentJSON.formID(region),
                    "position": AgentJSON(light.position),
                    "colour": AgentJSON(light.color * tint)
                ]
            }
        })
        return .object(result)
    }

    static func roomState(_ room: RoomLightingBlend, cell: RenderLighting?) -> AgentJSON {
        let current: AgentJSON = room.room.map { AgentJSON($0) } ?? .null
        let from: AgentJSON = room.fromRoom.map { AgentJSON($0) } ?? .null
        let ambient: AgentJSON = room.lighting(cell: cell).map { AgentJSON($0.ambientColor) }
            ?? .null
        return .object([
            "current": current, "from": from, "blend": AgentJSON(room.amount), "ambient": ambient
        ])
    }

    private func weatherLightingState(_ weather: ResolvedWeather) -> AgentJSON {
        let ambient = weather.directionalAmbient
        return [
            "sunlight": .init(weather.sunlightColor),
            "ambient": .init(weather.ambientColor),
            "directionalAmbient": [
                "positiveX": .init(ambient.positiveX), "negativeX": .init(ambient.negativeX),
                "positiveY": .init(ambient.positiveY), "negativeY": .init(ambient.negativeY),
                "positiveZ": .init(ambient.positiveZ), "negativeZ": .init(ambient.negativeZ)
            ],
            "skyUpper": .init(weather.skyUpper),
            "skyLower": .init(weather.skyLower),
            "horizon": .init(weather.horizon),
            "fog": [
                "nearColour": .init(weather.fogNearColor), "farColour": .init(weather.fogFarColor),
                "near": .init(weather.fogNearDistance), "far": .init(weather.fogFarDistance),
                "power": .init(weather.fogPower), "maximum": .init(weather.fogMaximum)
            ]
        ]
    }

    func postEffectState() -> AgentJSON {
        guard let session = game.gameSession else { return .null }
        let settings = session.renderer.postEffects
        let field = session.imageSpace.current
        let look = session.renderer.volumetricLight
        return [
            "ambientOcclusion": .bool(settings.ambientOcclusion),
            "characterLight": [
                "enabled": .bool(session.renderer.characterLightEnabled),
                "strength": .init(session.renderer.characterLightUniform.z)
            ],
            "actorCameraFade": .object(session.renderer.actorCameraFadeOuts.reduce(into: [:]) {
                unsafe $0[String(format: "%08X", $1.key)] = .init($1.value)
            }),
            "actorRefraction": .object(session.renderer.actorRefractionStrengths.reduce(into: [:]) {
                unsafe $0[String(format: "%08X", $1.key)] = .init($1.value)
            }),
            "fxaa": .bool(settings.fxaa),
            "hdrDisplay": [
                "enabled": .bool(session.renderer.displayHeadroom.enabled),
                "screenHeadroom": .init(session.renderer.displayHeadroom.screenHeadroom),
                "headroom": .init(session.renderer.displayHeadroom.headroom)
            ],
            "indirectLight": .bool(settings.indirectLight),
            "snowSubsurface": .bool(settings.snowSubsurface),
            "snowSparkles": .bool(settings.snowSparkles),
            "reflections": .bool(settings.reflections),
            "imageFlare": .bool(settings.imageFlare),
            "blur": [
                "radius": .init(field.blurRadius),
                "radialStrength": .init(field.radialBlur.strength),
                "radialCentre": .init(field.radialBlur.center),
                "radialLevel": .init(Float(settings.radialBlurLevel))
            ],
            "depthOfField": [
                "enabled": .bool(settings.depthOfField),
                "strength": .init(field.depthOfField.x),
                "distance": .init(field.depthOfField.y),
                "range": .init(field.depthOfField.z),
                "blurRadius": .init(field.depthOfFieldBlurRadius),
                "skySharp": .bool(field.depthOfFieldKeepsSkySharp),
                "sides": .string("\(field.depthOfFieldSides)"),
                "usesTarget": .bool(field.depthOfFieldUsesTarget),
                "focusesCentre": .bool(field.depthOfFieldFocusesCentre),
                "centreWeight": .init(session.renderer.depthOfFieldFocus.centreWeight)
            ],
            "volumetricLight": [
                "enabled": .bool(settings.volumetricLight),
                "grid": .string(settings.volumetricGrid.description),
                "intensity": .init(look.intensity),
                "customColor": .init(look.customColorContribution),
                "density": .init(look.densityContribution),
                "phaseContribution": .init(look.phaseFunctionContribution),
                "scattering": .init(look.phaseFunctionScattering),
                "samplingRange": .init(look.samplingRangeFactor)
            ]
        ]
    }

    func projectileVisualState() -> AgentJSON {
        EffectReads(owner: self).projectileVisualState()
    }

    func soundMixState() -> AgentJSON {
        EffectReads(owner: self).soundMixState()
    }

    /// The bone each skin decal on `actor` rides, or `feet` for one without a bone.
    func skinDecalBones(of actor: ReferenceKey) -> [String] {
        let skin = game.effects.skinDecals
        return skin.owners.filter { $0.value == actor }.keys.sorted()
            .map { skin.bones[$0] ?? "feet" }
    }

    /// Each live visual effect, and the count of decals placed in the world.
    func visualEffectsState() -> [String: AgentJSON] {
        [
            "visuals": .array(game.effects.visualEffects.instances.map { instance in
                var fields = Self.visualFields(instance)
                fields["particles"] = Self
                    .particleFields(game.effects.particles(ofEffect: instance.id))
                return .object(fields)
            }),
            "worldDecals": .init(game.effects.decals.decals.count)
        ]
    }

    /// Null for an effect whose model carries no particle systems yet.
    static func particleFields(
        _ particles: (origin: SIMD3<Float>, live: [(String, Int)])?
    ) -> AgentJSON {
        guard let particles else { return .null }
        return [
            "origin": .array(
                [particles.origin.x, particles.origin.y, particles.origin.z]
                    .map(AgentJSON.init)
            ),
            "live": .array(particles.live.map { ["system": .string($0.0), "count": .init($0.1)] })
        ]
    }

    private static func visualFields(_ instance: VisualEffectInstance) -> [String: AgentJSON] {
        let name = { (key: ReferenceKey) in key == .player ? "player" : "\(key)" }
        let anchor = switch instance.anchor {
        case let .actor(key): "actor \(name(key))"
        case let .node(key, node): "node \(node) of \(name(key))"
        case .point, .surface, .facing: "point"
        case let .weapon(key, hold):
            hold == .offHand ? "left weapon of \(name(key))" : "weapon of \(name(key))"
        }
        return [
            "name": .string(instance.spec.name),
            "anchor": .string(anchor),
            "cause": .string(instance.cause.rawValue),
            "facing": instance.facing.map { .string(name($0)) } ?? .null,
            "secondsLeft": instance.duration
                .map { AgentJSON(max(0, $0 - instance.elapsed)) } ?? .null
        ]
    }

    func treeWindState() -> AgentJSON {
        guard let session = game.gameSession else { return .null }
        return [
            "clock": .init(session.renderer.treeClock.seconds),
            "animationTime": .init(session.renderer.animationTime),
            "leafDampenStart": .init(TreeWindPolicy.leafDampenStart),
            "leafDampenEnd": .init(TreeWindPolicy.leafDampenEnd),
            "boneWind": .array(
                [TreeWindPolicy.boneWind.x, TreeWindPolicy.boneWind.y, TreeWindPolicy.boneWind.z]
                    .map { AgentJSON($0) }
            ),
            "bonesMove": true,
            "boneDetailPerUnit": .init(session.renderer.objectDetailPerUnit)
        ]
    }

    func waterFlowState() -> AgentJSON {
        guard let session = game.gameSession else { return .null }
        let maps = session.renderer.waterFlowMaps()
        return [
            "planes": .init(session.renderer.scene.water.count),
            "flowMaps": .array(maps.map { .string($0.path) }),
            "loaded": .init(maps.filter(\.loaded).count),
            "cubeMaps": .array(session.renderer.waterCubeMaps().map { .string($0.path) }),
            "cubeMapsLoaded": .init(session.renderer.waterCubeMaps().filter(\.loaded).count)
        ]
    }

    /// The `SPGD` records the rain and snow box draws, and how many particles it drew.
    func precipitationState() -> AgentJSON {
        guard let session = game.gameSession else { return .null }
        let snapshot = session.renderer.precipitation.snapshot
        return [
            "records": .array(snapshot.records.map(AgentJSON.string)),
            "rainParticles": .init(snapshot.rainLiveCount),
            "snowParticles": .init(snapshot.snowLiveCount),
            "roofOccluded": .bool(snapshot.roofOccluded)
        ]
    }

    func healthCueState() -> AgentJSON {
        let cues = game.effects.healthCues
        return [
            "heartbeat": cues.heartbeat.map { .string("\($0)") } ?? .null,
            "pulseEnabled": .bool(cues.pulseEnabled),
            "pulsing": .bool(cues.pulsing),
            "pulseCount": .init(cues.pulseCount),
            "lastPulseStrength": cues.lastPulseStrength.map { .init($0) } ?? .null,
            "modifierFound": .bool(game.effects.records.lowHealthModifier != nil)
        ]
    }
}

extension AgentRenderStateReads {
    /// Reads the projectile and sound mix state.
    struct EffectReads {
        let owner: AgentRenderStateReads
    }
}

extension AgentRenderStateReads.EffectReads {
    func projectileVisualState() -> AgentJSON {
        let live = owner.game.combat.liveProjectiles
        return [
            "flying": .array(live.map { projectile in
                [
                    "id": .init(projectile.id),
                    "model": projectile.profile.visuals.model.map(AgentJSON.string) ?? .null,
                    "lit": .bool(projectile.profile.visuals.light != nil),
                    "position": .init(projectile.position)
                ]
            }),
            "flashLights": .array(owner.game.effects.flashLights.map { flash in
                ["light": .string(flash.light.description), "strength": .init(flash.strength)]
            }),
            "beams": .array(owner.game.effects.beams.map { beam in
                [
                    "model": .string(beam.model), "caster": .string(beam.caster.description),
                    "length": .init(beam.length), "direction": .init(beam.direction),
                    "alpha": .init(beam.alpha), "age": .init(beam.elapsed)
                ]
            }),
            "flames": .array(owner.game.effects.flames.map { flame in
                [
                    "model": .string(flame.model), "position": .init(flame.position),
                    "direction": .init(flame.direction),
                    "lengthShare": .init(flame.lengthShare), "lit": .bool(flame.light != nil),
                    "particles": AgentRenderStateReads
                        .particleFields(owner.game.effects.particles(ofEffect: flame.instanceID))
                ]
            }),
            "heldLights": .array(owner.game.effectsWorld.heldLights().map { held in
                [
                    "holder": .string(held.holder.description),
                    "model": .string(held.model.path),
                    "position": .init(held.light.position), "radius": .init(held.light.radius)
                ]
            }),
            "transientLights": .init(
                owner.game.gameSession?.renderer.transientPointLights
                    .count ?? 0
            )
        ]
    }

    func soundMixState() -> AgentJSON {
        guard let engine = owner.game.gameSession?.worldAudio, let mix = engine.soundMix else {
            return .null
        }
        let inputs = mix.inputs
        var roles: [String: AgentJSON] = [:]
        for role in SoundCategoryRole.allCases {
            guard let category = mix.roles[role] else { continue }
            let level = mix.level(of: category)
            roles[role.rawValue] = [
                "category": .string(mix.categories[category.rawValue]?.editorID ?? "\(category)"),
                "gain": .init(level.gain),
                "paused": .bool(level.paused)
            ]
        }
        return [
            "menuMode": .bool(inputs.menuMode),
            "loading": .bool(inputs.loading),
            "dialogue": .bool(inputs.dialogue),
            "submerged": .bool(inputs.submerged),
            "statsMenu": .bool(inputs.statsMenu),
            "menuLevel": .init(mix.menuLevel),
            "dialogueLevel": .init(mix.dialogueLevel),
            "musicLevel": .init(mix.musicLevel),
            "timePitch": .init(mix.timePitch),
            "otherVoicesLevel": .init(engine.voiceMix.othersGain),
            "roles": .object(roles),
            "menuValues": .object(Dictionary(uniqueKeysWithValues: mix.menuValues.map { id, value in
                let category = mix.categories[id]
                return (category.map(SoundCategoryMix.menuKey) ?? "\(id)", AgentJSON(value))
            }))
        ]
    }
}

extension AgentRenderStateReads {
    func soundsState() -> AgentJSON {
        guard let audio = game.gameSession?.worldAudio else { return .null }
        func place(_ position: SIMD3<Float>?) -> AgentJSON {
            position.map(AgentJSON.init) ?? .null
        }
        let now = audio.playbackClockSeconds
        return [
            "running": .bool(audio.isRunning),
            "playing": .array(audio.sources.map { source in
                [
                    "id": .init(source.id),
                    "file": .string(source.name),
                    "category": .string(source.category.rawValue),
                    "position": place(source.placedPosition),
                    "loops": .bool(source.loops),
                    "rate": .init(source.rate),
                    "gain": .init(source.gain),
                    "released": .bool(source.released),
                    "paused": .bool(source.mixPaused),
                    "seconds": .init(Float(max(now - source.startClockSeconds, 0)))
                ]
            }),
            "started": .array(audio.recentStarts.reversed().map { start in
                [
                    "id": .init(start.id),
                    "file": .string(start.name),
                    "category": .string(start.category.rawValue),
                    "position": place(start.worldPosition),
                    "loops": .bool(start.loops),
                    "rate": .init(start.rate),
                    "gain": .init(start.gain),
                    "secondsAgo": .init(Float(max(now - start.clockSeconds, 0)))
                ]
            })
        ]
    }
}
