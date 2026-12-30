// The game natives reach saves, menus, effects, sounds, paths, and references.

import Foundation
import Metal
import OpenSkyActorsInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
@testable import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ScriptGameNativesTests {
    private let host = ScriptHost()
    private let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
    private var natives: PapyrusGameNatives {
        bridge.gameNatives
    }

    private static let actor = ReferenceKey.generated(3)

    init() {
        ScriptWorldAdapter(game: host).sessionBindings.fillGameNatives(bridge: bridge)
    }

    @Test func savesMenusAndEffectsReachTheirPorts() {
        host.fakeSaveGames.requestSaveResult = true
        #expect(natives.requestSave?(true) == true)
        natives.quitToMainMenu?()
        natives.quitGame?()
        natives.showTitleSequenceMenu?(true)
        natives.startTitleSequence?("Intro")
        natives.screenBlood?(3)
        natives.clearTempEffects?()
        natives.toggleCollisions?()
        natives.showFirstPersonGeometry?(true)
        #expect(natives.takeScreenshot?("Shot") == false)
        #expect(natives.centerOnCell?("WhiterunExterior01") == true)
        #expect(host.quitToMainMenuCallCount == 1)
        #expect(host.quitApplicationCallCount == 1)
        #expect(host.fakeTitleSequence.showCalls == [true])
        #expect(host.fakeEffects.splatterScreenCountCalls == [3])
        #expect(host.fakeEffects.clearTemporaryBloodCallCount == 1)
        #expect(host.fakeMenuWorld.teleportPlayerCalls.count == 1)
    }

    /// `TakeScreenshot("inn")` writes TGA content to `inn.bmp`, over an older file.
    @Test func aScreenshotIsATGAImageWithABitmapName() throws {
        let renderer = try #require(FakeRendererPort())
        let folder = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String) -> Bool {
            ScriptSessionBindingsAdapter.writeScreenshot(
                named: name, renderer: renderer, size: CGSize(width: 2, height: 1), folder: folder
            )
        }
        #expect(!write("inn"))
        let description = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: 2, height: 1, mipmapped: false
        )
        renderer.offscreenFrame = renderer.device.makeTexture(descriptor: description)
        #expect(!write(""))
        #expect(!write("../inn"))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(write("inn"))
        let file = folder.appending(path: "inn.bmp")
        try Data("old".utf8).write(to: file)
        #expect(write("inn"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["inn.bmp"])
        // A TGA header holds the width at byte 12 and the height at byte 14.
        #expect(try Array(Data(contentsOf: file))[12 ..< 16] == [2, 0, 1, 0])
        #expect(ScriptSessionBindingsAdapter.screenshotFolder.lastPathComponent == "OpenSky")
    }

    @Test func playerRulesReachCrimeMagicAndPackages() {
        natives.setGodMode?(true)
        natives.setFootIK?(false)
        natives.clearPrison?()
        natives.setPlayerReportsCrime?(true)
        #expect(natives.playerGrabbedReference?() == nil)
        #expect(natives.packageLocation?(Self.actor) == nil)
        #expect(natives.forceRagdoll?(Self.actor) == false)
        #expect(natives.setEyeTexture?(.player, Self.actor) == false)
        #expect(host.fakeCrime.clearPrisonCallCount == 1)
        #expect(host.fakeActorGraphs.footIk == false)
        #expect(host.fakePackages.packageLocationCalls == [Self.actor])
    }

    /// A paralysed, knocked down, or riding actor does not change its stance.
    @Test func startSneakingNeedsAnActorOnItsFeet() {
        let magic = host.fakeMagic.archetypeActions
        let knockdowns = host.fakeRagdoll.knockdowns
        let vehicles = FakeVehiclePort()
        host.fakeVehicleWorld.vehicles = vehicles
        magic.influenceResult = ActorMagicInfluence(isParalysed: true)
        natives.toggleActorSneak?(Self.actor)
        magic.influenceResult = ActorMagicInfluence()
        knockdowns.isKnockedDownResult = true
        natives.toggleActorSneak?(Self.actor)
        knockdowns.isKnockedDownResult = false
        vehicles.core.mounts[Self.actor] = .player
        natives.toggleActorSneak?(Self.actor)
        #expect(host.fakeActorGraphs.toggleSneakOnceCalls.isEmpty)
        vehicles.core.mounts = [:]
        natives.toggleActorSneak?(Self.actor)
        #expect(host.fakeActorGraphs.toggleSneakOnceCalls == [Self.actor])
    }

    @Test func referenceRulesNeedTheirReference() {
        #expect(natives.clearExtraArrows?(Self.actor) == 0)
        #expect(natives.resetCell?(Self.actor) == false)
    }

    @Test func clearExtraArrowsPullsOutTheArrowsOfTheActor() {
        let archery = FakeArcheryRuntimePort()
        archery.projectiles.removeArrowsResult = 2
        host.fakeCombat.archery = archery
        #expect(natives.clearExtraArrows?(Self.actor) == 2)
        #expect(archery.projectiles.removeArrowsCalls == [Self.actor])
    }

    @Test func theScriptsUseReachesTheStreamerWithItsFlag() throws {
        #expect(natives.playerActivate?(Self.actor, true) == nil)
        #expect(natives.activationKind?(Self.actor) == nil)
        #expect(natives.isNameless?(Self.actor) == false)
        host.fakeStreamer.referenceEntryKeyResult = try FakeRuntimeStateWorld
            .referenceEntry(objectID: 0x20)
        #expect(natives.playerActivate?(Self.actor, true) == nil)
        #expect(natives.activationKind?(Self.actor) == .other)
        host.fakeStreamer.residents.scriptUseResult = true
        #expect(natives.playerActivate?(Self.actor, false) == true)
        host.fakeStreamer.residents.residentInteractionResult = PlacedInteraction(
            reference: FormID(0x20), base: FormID(0x700), position: .zero, name: "Lever",
            action: .activate, actionLabel: "Activate", sounds: nil
        )
        host.fakeStreamer.residents.scriptActivateResult = true
        #expect(natives.playerActivate?(Self.actor, true) == true)
        let call = try #require(host.fakeStreamer.residents
            .scriptActivateCalls.first)
        #expect(call.target.interaction.reference == FormID(0x20))
        #expect(call.defaultProcessingOnly)
    }

    @Test(arguments: [
        ("DOOR", PapyrusActivationKind.ordinaryDoor), ("FURN", .furniture), ("STAT", .fixed),
        ("IDLM", .fixed), ("CONT", .container), ("LIGH", .fixedLight), ("MISC", .item),
        ("ACTI", .other)
    ])
    func theBaseRecordNamesTheKind(type: String, kind: PapyrusActivationKind) throws {
        let plugin = try ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup(
                type, contents: ESMFixture.record(type, formID: 0x700, data: Data())
            )
        )
        let records = PlacedRecordLookup(index: LoadOrderRecordIndex(plugins: [
            ("test.esm", plugin)
        ]))
        let entry = try FakeRuntimeStateWorld.referenceEntry(objectID: 0x20)
        #expect(ScriptReferenceBindingsAdapter.activationKind(of: entry, records: records) == kind)
        #expect(!records.isCarriedLight(FormID(0x700)))
        #expect((records.activationBase(FormID(0x700)) == nil)
            == ["STAT", "IDLM", "LIGH"].contains(type))
    }

    @Test func clearingArrowsWithoutArcheryRemovesNone() throws {
        host.fakeStreamer.referenceEntryKeyResult = try FakeRuntimeStateWorld
            .referenceEntry(objectID: 0x20)
        #expect(natives.clearExtraArrows?(Self.actor) == 0)
    }
}

extension ScriptGameNativesTests {
    /// The fade shows on the drawn body, and the end runs once it is gone.
    @Test func aResetBodyFadesOutOnlyWhileItIsLoaded() throws {
        let session = FakeGameSessionPort()
        session.instancePoses = RenderInstancePoses()
        host.gameSession = session
        let fades = ScriptWorldAdapter(game: host, stage: nil).bodyFades
        fades.fill(bridge: bridge)
        let fadeOut = try #require(bridge.natives.actor.fadeOutBody)
        var ends = 0
        let refused = fadeOut(Self.actor, 0.5) { ends += 1 }
        #expect(!refused)
        let entry = try FakeRuntimeStateWorld.referenceEntry(objectID: 0x20)
        host.fakeStreamer.referenceEntryKeyResult = entry
        let taken = fadeOut(Self.actor, 0.5) { ends += 1 }
        #expect(taken)
        fades.advance(by: 0.25)
        #expect(session.instancePoses.bodyFades == [entry.formID.rawValue: 0.5])
        bridge.natives.actor.fadeBodyBackIn?(Self.actor)
        let again = fadeOut(Self.actor, 0.5) { ends += 1 }
        #expect(again)
        fades.advance(by: 0.5)
        #expect(session.instancePoses.bodyFades == [entry.formID.rawValue: 1])
        #expect(ends == 0)
        fades.advance(by: 0.25)
        #expect(ends == 1)
        fades.advance(by: 0.5)
        fades.advance(by: 0.5)
        #expect(session.instancePoses.bodyFades.isEmpty)
        #expect(ends == 1)
    }

    /// A loaded save drops the fades of the session. Its own go on in the first update; a body
    /// that is not there gets its reset at once.
    @Test func theResetFadesOfASaveGoOn() throws {
        let session = FakeGameSessionPort()
        session.instancePoses = RenderInstancePoses()
        host.gameSession = session
        let world = ScriptWorldAdapter(game: host, stage: nil)
        world.state.bridge = bridge
        let fades = world.bodyFades
        fades.fill(bridge: bridge)
        let store = bridge.worldState
        func save(share: Float) {
            store.set(ActorDeathState(isDead: true), for: Self.actor)
            bridge.updateScriptedState(of: Self.actor) { $0.setValue("waitingReset", share) }
            bridge.resumeWaitingResets()
        }
        let entry = try FakeRuntimeStateWorld.referenceEntry(objectID: 0x20)
        host.fakeStreamer.referenceEntryKeyResult = entry
        let taken = bridge.natives.actor.fadeOutBody?(.generated(9), 0.5) {}
        #expect(taken == true)
        save(share: 0.5)
        #expect(bridge.natives.actor.fadedShares?().isEmpty == true)
        fades.advance(by: 0)
        #expect(bridge.natives.actor.fadedShares?() == [Self.actor: 0.5])
        fades.advance(by: 0.25)
        fades.advance(by: 0.25)
        #expect(store.component(ActorDeathState.self, for: Self.actor)?.isDead == true)
        fades.advance(by: 0)
        #expect(store.component(ActorDeathState.self, for: Self.actor) == nil)

        host.fakeStreamer.referenceEntryKeyResult = nil
        save(share: 0.5)
        fades.advance(by: 0)
        #expect(store.component(ActorDeathState.self, for: Self.actor) == nil)
    }

    /// The scene hides the object until a cell build has left it out.
    @Test func aDisabledObjectFadesInTheScene() throws {
        let session = FakeGameSessionPort()
        session.instancePoses = RenderInstancePoses()
        host.gameSession = session
        let world = ScriptWorldAdapter(game: host, stage: nil)
        world.state.bridge = bridge
        world.bodyFades.fill(bridge: bridge)
        let entry = try FakeRuntimeStateWorld.referenceEntry(objectID: 0x20)
        host.fakeStreamer.referenceEntryKeyResult = entry
        let formID = entry.formID.rawValue
        session.drawingResult = .outOfView
        bridge.natives.objectFade.start?(Self.actor, false, 4)
        #expect(bridge.natives.objectFade.fadesIn?(Self.actor) == false)
        world.bodyFades.advance(by: 0.1)
        #expect(session.instancePoses.bodyFades == [formID: 0])
        session.drawingResult = .inView
        for _ in 0 ..< 21 {
            world.bodyFades.advance(by: 0.1)
        }
        #expect(session.instancePoses.bodyFades == [formID: 1])
        let store = bridge.worldState
        #expect(store.component(ReferenceEnableState.self, for: Self.actor) == .disabled)
        session.drawingResult = .noModel
        world.bodyFades.advance(by: 0.1)
        #expect(session.instancePoses.bodyFades.isEmpty)

        bridge.natives.objectFade.start?(Self.actor, true, nil)
        bridge.natives.objectFade.cancel?(Self.actor)
        #expect(bridge.natives.objectFade.fadesIn?(Self.actor) == nil)
        bridge.natives.objectFade.replace?([Self.actor])
        #expect(world.state.objectFades.fadesIn(Self.actor) == false)
        host.fakeStreamer.referenceEntryKeyResult = nil
        world.bodyFades.advance(by: 5)
        #expect(world.state.objectFades.fadesIn(Self.actor) == nil)
    }

    @Test func soundsAndPathsNeedTheirSession() {
        #expect(natives.playSound?(Self.actor, .player, 1) == 0)
        natives.stopSound?(1)
        natives.setSoundVolume?(1, 0.5)
        natives.setParticleGeometry?(nil, 1)
        natives.fade?(PapyrusFade(fadingOut: true, black: true, secondsBeforeFade: 0, duration: 1))
        #expect(natives.pathToReference?(Self.actor, .player, 1, 2) == false)
        host.fakeMovieWorld.playBinkResult = true
        let movie = PapyrusBinkRequest(
            fileName: "Intro.bik", interruptible: true, muteAudio: false, muteMusic: false,
            letterbox: true
        )
        #expect(natives.playBink?(movie, 4) == true)
        #expect(host.fakeStreamer.actors.moveActorCalls.isEmpty)
    }

    @Test func constraintsGoThroughThePhysicsBindings() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        let first = PapyrusConstraintEnd(reference: Self.actor, node: "NPC Head")
        let second = PapyrusConstraintEnd(reference: .player, node: "NPC Spine")
        #expect(natives.addBallAndSocket?(first, second) == .returned(.boolean(false)))
        #expect(natives.removeConstraints?(first, second) == false)
    }
}
