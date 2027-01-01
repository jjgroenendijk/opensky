import Foundation

// Every state query and the player's debug commands answer from the fakes: each one either
// returns or fails with a typed error, and none reaches a port it should not.

import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct AgentSweepTests {
    private let host = AgentHost()
    private let world: AgentWorldAdapter

    init() {
        host.fakeMovies.readout = MoviePlaybackReadout(loading: false, interruptible: true)
        host.fakeScenes.sceneSnapshot = SceneControlSnapshot(playing: [], trace: [], lines: [])
        host.fakeScripts.scriptsSnapshot = .empty
        host.fakeMagic.weaponEnchantments.enchantmentCacheReadout = .empty
        host.fakeJournalMenu.snapshot = .empty
        host.fakeDialogueMenu.snapshot = .empty
        host.fakeFollowerCommands.phase = .idle
        host.fakeFollowerCommands.settings = .vanilla
        host.fakeMounts.phase = .none
        host.fakeMounts.settings = .vanilla
        host.fakeRagdoll.deathSettings = .vanilla
        host.fakeEffects.visualEffects = VisualEffectRuntime()
        host.fakeEffects.decals = DecalRuntime()
        let idles = FakeIdlePort()
        idles.idleSnapshotResult = .unavailable
        host.fakeIdleWorld.idles = idles
        host.fakeRenderControls.frameStatsSnapshot = .empty
        host.fakeWorldState.snapshotResult = .empty
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    private func answers(_ query: AgentStateQuery) -> Bool {
        do {
            _ = try world.query(query)
            return true
        } catch {
            return false
        }
    }

    private func handles(_ command: AgentDebugCommand) -> Bool {
        do {
            _ = try world.perform(command)
            return true
        } catch {
            return false
        }
    }

    @Test func readoutsWithoutAReferenceAnswer() {
        let queries: [AgentStateQuery] = [
            .target, .scenes, .scripts(reference: nil), .objects(reference: nil),
            .effects(reference: nil), .nodes(reference: nil), .flight(reference: nil),
            .mount(reference: nil),
            .paired, .favor, .impulses, .changes(limit: 5), .time, .frame
        ]
        let answered = queries.filter(answers)
        #expect(
            answered.count == queries.count,
            "\(Set(queries.map { "\($0)" }).subtracting(answered.map { "\($0)" }))"
        )
    }

    @Test func playerReadoutsReachTheirPorts() {
        let queries: [AgentStateQuery] = [
            .player, .actors(radius: 1024), .quest("NoSuchQuest"), .packages(reference: "player"),
            .scripts(reference: "player"),
            .objects(reference: "player"), .effects(reference: "player"),
            .nodes(reference: "player"), .flight(reference: "player"),
            .actorValue(reference: "player", name: "Health"), .global("NoSuchGlobal"), .view,
            .profile
        ]
        for query in queries {
            _ = answers(query)
        }
        #expect(!answers(.quest("NoSuchQuest")))
    }

    @Test func playerDebugCommandsAnswer() {
        let commands: [AgentDebugCommand] = [
            .weather(nil), .weather("NoSuchWeather"), .overlay(name: "wireframe", enabled: true),
            .channel("off"), .shadows("low"), .cartMode(true), .loadScreen(nil), .skipBink,
            .titles("off"), .raceMenu(limited: false), .skillsMenu(sky: nil, levels: 0),
            .teammate(reference: "player", on: true),
            .relationship(reference: "player", rank: 1), .passTime(hours: 1, sleeping: false),
            .perk(editorID: "NoSuchPerk", owned: true), .beastForm("none"),
            .gamepad(count: 1, press: []), .sound(on: false), .settings([]),
            .profile(on: false, out: nil), .profile(on: true, out: nil),
            .setQuestStage(quest: "NoSuchQuest", stage: 10),
            .addItem(reference: "player", item: "NoSuchItem", count: 1),
            .removeItem(reference: "player", item: "NoSuchItem", count: 1),
            .subGraphEvent(reference: "player", event: "Idle"),
            .subGraphVariable(reference: "player", name: "x", value: 1),
            .knock(reference: "player", damage: 1), .fastTravel(marker: "NoSuchMarker"),
            .translate(reference: "player", position: SIMD3(0, 0, 100), speed: 100),
            .angle(reference: "player", degrees: SIMD3(0, 0, 90))
        ]
        for command in commands {
            _ = handles(command)
        }
        #expect(!handles(.setQuestStage(quest: "NoSuchQuest", stage: 10)))
        #expect(!handles(.profile(on: true, out: nil)))
    }

    @Test func aHeldLightShowsItsHolderPlaceAndRadius() throws {
        host.fakeEffectsWorld.heldLightsResult = [HeldLight(
            holder: .player,
            model: VisualEffectModel(path: "torch.nif", transform: matrix_identity_float4x4),
            light: RenderPointLight(
                position: SIMD3(1, 2, 3), radius: 512, color: SIMD3(repeating: 1),
                falloffExponent: 1
            )
        )]
        guard
            case let .object(fields) = try world.query(.frame),
            case let .object(visuals) = fields["projectileVisuals"]
        else {
            Issue.record("no projectile visuals")
            return
        }
        let expected: AgentJSON = .array([.object([
            "holder": .string(ReferenceKey.player.description), "model": .string("torch.nif"),
            "position": .init(SIMD3<Float>(1, 2, 3)), "radius": .init(Float(512))
        ])])
        #expect(visuals["heldLights"] == expected)
    }

    @Test func aFlameShowsTheParticlesOfEachSystem() throws {
        host.fakeEffects.flames = [LiveFlame(
            number: 1, model: "flame.nif", transform: matrix_identity_float4x4, light: nil,
            lengthShare: 0.5
        )]
        host.fakeEffects.particlesResult = (SIMD3(1, 2, 3), [("Spray", 7)])
        guard
            case let .object(fields) = try world.query(.frame),
            case let .object(visuals) = fields["projectileVisuals"],
            case let .array(flames) = visuals["flames"],
            case let .object(flame) = flames.first
        else {
            Issue.record("no flame")
            return
        }
        #expect(flame["lengthShare"] == .init(Float(0.5)))
        #expect(flame["direction"] == .init(SIMD3<Float>(0, 1, 0)))
        #expect(flame["particles"] == [
            "origin": .array([1, 2, 3].map { AgentJSON(Float($0)) }),
            "live": .array([["system": .string("Spray"), "count": .init(7)]])
        ])
    }
}

@MainActor
struct AgentEventTapTests {
    private let host = AgentHost()
    private let seam = FakeActivationGateSeamPort()

    init() {
        seam.refusals = FrameSchedule()
        host.fakeStreamer.activationGate = seam
        host.fakeStreamer.events.onCellAttached = FrameSchedule()
        host.fakeStreamer.events.onCellDetached = FrameSchedule()
        host.fakeStreamer.events.onInteraction = FrameSchedule()
        host.fakeScripts.scriptsSnapshot = .empty
        host.fakeCombat.meleeCombatSnapshot = .unavailable
    }

    @Test func theFirstPollTapsTheStreamersEvents() {
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        world.pollEvents { _, _ in }
        #expect(host.fakeStreamer.events.onCellAttached.registeredPhases == [.agentEvents])
    }

    /// Each refusal of the use key is one event with its reason, and a lock adds its level.
    @Test func aRefusedUseNamesItsReason() {
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        world.pollEvents { _, _ in }
        let target = InteractionTarget(
            interaction: PlacedInteraction(
                reference: FormID(0x41), base: FormID(0x40), position: .zero, name: "Chest",
                action: .open, actionLabel: "Open", sounds: nil
            ),
            hitPosition: .zero, distance: 10
        )
        let refusals: [ActivationRefusal] = [
            .locked(level: 25, key: nil), .filteredByPerk, .mounted, .inert, .blocked, .refusedUse,
            .beastForm, .notice("Someone else is using this.")
        ]
        for refusal in refusals {
            seam.refusals(ActivationRefusalEvent(target: target, refusal: refusal))
        }
        var events: [[String: AgentJSON]] = []
        world.pollEvents { kind, data in
            if kind == AgentEventKind.activationRefused {
                events.append(data)
            }
        }
        #expect(events.map { $0["reason"] } == [
            .string("locked"), .string("perk"), .string("mounted"), .string("inert"),
            .string("blocked"), .string("refusedUse"), nil, nil
        ])
        #expect(events.first?["lockLevel"] == .number(25))
        #expect(events.allSatisfy { $0["name"] == .string("Chest") })
    }
}
