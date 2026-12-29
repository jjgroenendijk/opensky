import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPerception
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldState
import simd

/// What `AIDetectionSenseAdapter` reads from the session.
@MainActor
public protocol AIDetectionSenseHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var perception: any PerceptionPort { get }
    var perks: any PerkPort { get }
    var renderer: (any RendererPort)? { get }
}

/// The cached light of every actor, shared by the adapters built each frame.
public final class DetectionLightMemory {
    var cache = DetectionLightCache()

    public init() {}
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIDetectionSenseAdapter {
    public let game: any AIDetectionSenseHost
    let light: DetectionLightMemory

    public init(game: any AIDetectionSenseHost, light: DetectionLightMemory) {
        self.game = game
        self.light = light
    }
}

extension AIDetectionSenseAdapter {
    /// `Sneak`, `Invisibility`, and `Movement Noise Mult` in the vanilla table.
    private static let sneakIndex: Int32 = 15
    private static let invisibilityIndex: Int32 = 54
    private static let blindnessIndex: Int32 = 84
    private static let movementNoiseMultIndex: Int32 = 92

    public func sneakSkill(of actor: ReferenceKey) -> Float {
        actorValue(Self.sneakIndex, of: actor) ?? DetectionTargetTraits.startingSkill
    }

    public func blindness(of actor: ReferenceKey) -> Float {
        actorValue(Self.blindnessIndex, of: actor) ?? 0
    }

    public func hasNightEye(_ actor: ReferenceKey) -> Bool {
        guard let index = ActorValueIdentity.index(named: "Night Eye") else { return false }
        return (actorValue(index, of: actor) ?? 0) > 0
    }

    /// The player rule on the Sneak skill, then the sneak skill perks.
    private func playerEffectiveSneak() -> Float? {
        guard let settings = game.perception.runtime?.settings else { return nil }
        return perk(
            settings.playerSneakBase.value
                + settings.playerSneakMult.value * sneakSkill(of: .player),
            at: .modDetectionSneakSkill,
            of: .player
        )
    }

    /// 100 times the largest channel of an interior's ambient colour. Infinite outdoors.
    private func interiorLightCap() -> Float {
        guard let ambient = game.renderer?.scene.lighting?.ambientColor else { return .infinity }
        return Self.fullLight * max(ambient.x, ambient.y, ambient.z)
    }

    /// The light level of a linear light of 1, and of a target without a renderer.
    private static let fullLight: Float = 100

    /// The light the middle point of `actor` stands in, and its perks on that light for an
    /// observer without and with Night Eye.
    private func addLight(
        to traits: inout DetectionTargetTraits, of actor: ReferenceKey, middle: SIMD3<Float>
    ) {
        let settings = game.perception.runtime?.settings ?? .synthetic
        let cap = interiorLightCap()
        let level = cachedLight(of: actor, middle: middle)
        let offset = DetectionLightRule.offset(
            isExterior: isExterior, cap: cap, settings: settings
        )
        func perked(hasNightEye: Bool) -> Float {
            perk(
                DetectionLightRule.adjusted(
                    level, hasNightEye: hasNightEye, offset: offset, settings: settings
                ),
                at: .modDetectionLight, of: actor
            )
        }
        traits.lightLevel = level
        traits.interiorLightCap = cap
        traits.perkedLight = DetectionPerkedLight(
            plain: perked(hasNightEye: false), withNightEye: perked(hasNightEye: true)
        )
    }

    private var isExterior: Bool {
        game.renderer?.scene.lighting == nil
    }

    /// The player's detection perks apply once a frame, with no observer bound:
    /// no vanilla perk at these entry points tests the observer tab.
    public func playerDetectionTraits(middle: SIMD3<Float>) -> DetectionTargetTraits {
        var traits = DetectionTargetTraits(
            equippedWeight: game.inventory.armourWeights.playerWornArmourWeight,
            muffle: actorValue(Self.movementNoiseMultIndex, of: .player) ?? 0,
            actionSound: sound.playerSwingSound(),
            sneakSkill: sneakSkill(of: .player),
            isInvisible: (actorValue(Self.invisibilityIndex, of: .player) ?? 0) > 0,
            movementMultiplier: perk(1, at: .modDetectionMovement, of: .player)
        )
        addLight(to: &traits, of: .player, middle: middle)
        traits.effectiveSneakSkill = playerEffectiveSneak()
        if let size = game.effectsWorld.race(of: .player)?.details.properties?.size {
            traits.sizeFactor = DetectionTargetTraits.sizeFactor(raceSize: Int(size))
        }
        return traits
    }

    /// `value` after the perks `actor` owns.
    private func perk(
        _ value: Float, at entryPoint: PerkEntryPoint, of actor: ReferenceKey
    ) -> Float {
        game.perks.modified(
            value,
            at: entryPoint,
            on: actor,
            subjects: { _ in PerkEvaluationSubjects(owner: actor) },
            seams: ConditionContext()
        )
    }

    /// An NPC as a target, with its own stealth perks. Its armour weight is left out,
    /// because a target is seen standing still.
    public func actorDetectionTraits(of actor: ReferenceKey, middle: SIMD3<Float>)
        -> DetectionTargetTraits
    {
        var traits = DetectionTargetTraits(
            equippedWeight: 0,
            muffle: actorValue(Self.movementNoiseMultIndex, of: actor) ?? 0,
            actionSound: 0,
            sneakSkill: perk(sneakSkill(of: actor), at: .modDetectionSneakSkill, of: actor),
            isInvisible: (actorValue(Self.invisibilityIndex, of: actor) ?? 0) > 0,
            movementMultiplier: perk(1, at: .modDetectionMovement, of: actor)
        )
        addLight(to: &traits, of: actor, middle: middle)
        return traits
    }

    private func actorValue(_ index: Int32, of actor: ReferenceKey) -> Float? {
        guard
            let runtime = game.actorValues.runtime,
            let holder = game.actorWorld.actorValueHolder(for: actor)
        else { return nil }
        return runtime.value(at: index, on: holder)
    }

    /// What `GetLightLevel` returns for an actor whose middle point is `middle`.
    func scriptLightLevel(of actor: ReferenceKey, middle: SIMD3<Float>) -> Float {
        DetectionLightRule.scriptLevel(
            cachedLight(of: actor, middle: middle), isExterior: isExterior,
            cap: interiorLightCap(), settings: game.perception.runtime?.settings ?? .synthetic
        )
    }

    /// Whether the actor whose middle point is `middle` stands in the dark.
    func isDark(for actor: ReferenceKey, middle: SIMD3<Float>) -> Bool {
        guard isExterior else {
            return DetectionDarkness.isDarkIndoors(
                level: cachedLight(of: actor, middle: middle), hasNightEye: hasNightEye(actor)
            )
        }
        guard let session = game.gameSession, let weather = session.currentResolvedWeather
        else { return false }
        return DetectionDarkness.isDarkOutdoors(
            ambient: weather.ambientColor, hour: session.gameClock.hourOfDay,
            hasNightEye: hasNightEye(actor)
        )
    }

    private func cachedLight(of actor: ReferenceKey, middle: SIMD3<Float>) -> Float {
        light.cache.level(of: actor, at: game.renderer?.animationTime ?? 0) {
            sceneLight(at: middle)
        }
    }

    /// The ambient, directional, and every active point light of the scene.
    private func sceneLight(at position: SIMD3<Float>) -> Float {
        guard let renderer = game.renderer, let gameSession = game.gameSession else {
            return Self.fullLight
        }
        let scene = renderer.scene
        let interior = scene.lighting
        let weather = interior == nil ? gameSession.currentResolvedWeather : nil
        return DetectionLightSample(
            ambient: weather?.ambientColor ?? interior?.ambientColor
                ?? renderer.camera.ambientColor,
            directional: weather?.sunlightColor ?? interior?.directionalColor
                ?? renderer.camera.sunColor,
            pointLights: scene.pointLights.map {
                DetectionPointLight(position: $0.position, radius: $0.radius, colour: $0.color)
            }
        ).level(at: position)
    }
}
