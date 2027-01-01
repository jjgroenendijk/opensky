// The coordinators and adapters the session scope builds in more than one line: the
// menus, the object animation coordinators that share the "Animated objects" switch,
// and the parts that get session state as closures.

import AppKit
import MetalKit
import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyAgentAdapters
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCrime
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFactions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyInventory
import OpenSkyInventoryAdapters
import OpenSkyLoading
import OpenSkyMagic
import OpenSkyMagicAdapters
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyObjectAnimation
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgression
import OpenSkyProgressionAdapters
import OpenSkyQuests
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptAdapters
import OpenSkyScripting
import OpenSkySessionAdapters
import OpenSkySessionInterface
import OpenSkyStoryAdapters
import OpenSkyWorld
import OpenSkyWorldState

/// Builds parts of `GameSessionScope`, so the scope keeps only its wiring list.
struct GameSessionScopeFactories {
    unowned let scope: GameSessionScope
}

extension GameSessionScopeFactories {
    func makeSystemMenu() -> SystemMenuCoordinator {
        let menu = SystemMenuCoordinator(
            menuMode: scope.menuMode,
            movies: scope.swfMovies,
            hud: scope.hud,
            settings: scope.playerSettings,
            saves: scope.saveGames,
            survival: scope.survivalModeWorld,
            world: scope.ports
        )
        menu.topicSource = scope.messageWorld
        menu.bottomBar = scope.menuScreensWorld
        return menu
    }

    func makeSaveGames() -> SaveGameWorldAdapter {
        let saves = SaveGameWorldAdapter(game: scope.ports, now: { Date() })
        saves.onSaveFilesChanged = { [weak scope] in
            scope?.systemMenu.refreshRows()
            scope?.journalMenu.refreshRows()
        }
        return saves
    }

    func makeRaceMenu() -> RaceMenuCoordinator {
        RaceMenuCoordinator(
            menuMode: scope.menuMode,
            movies: scope.swfMovies,
            hud: scope.hud,
            world: scope.menuWorld.skillsRace,
            morphCounts: scope.worldData
                .map { FaceMorphCounts.resolve(store: $0.gameSettings) } ?? .vanilla
        )
    }

    func makeBookMenu() -> BookMenuCoordinator {
        BookMenuCoordinator(
            menuMode: scope.menuMode, movies: scope.swfMovies, hud: scope.hud,
            world: scope.menuScreensWorld,
            bookModel: BookModelPresenter(
                renderer: { [unowned scope] in scope.renderer },
                files: { [unowned scope] in scope.worldData?.scriptFileSystem }
            ),
            pictures: BookPictures(files: { [unowned scope] in scope.worldData?.scriptFileSystem }),
            questText: { [unowned scope] text, source in
                BookQuestTextReader(
                    journal: scope.journal, journalMenu: scope.journalMenu,
                    worldState: scope.worldState, streamer: scope.streamer,
                    inventory: scope.inventory
                ).text(text, source: source)
            }
        )
    }

    /// The 3D item of one item menu.
    func makeItemPreview(_ style: ItemPreviewStyle) -> ItemPreviewControls {
        let store = scope.playerSettingsStore
        return ItemPreviewControls(
            presenter: InventoryItemPreviewPresenter(style: style) { [unowned scope] in
                scope.worldData?.scriptFileSystem
            }
        ) {
            ItemPreviewLook(
                sensitivity: store.value(.lookSensitivity), invertsTilt: store.bool(.invertLook)
            )
        }
    }

    func makeContainerMenu() -> ContainerMenuController {
        ContainerMenuController(
            game: scope.ports, itemPreview: makeItemPreview(.items),
            books: { [unowned scope] in scope.menuScreens.book },
            playerName: { [unowned scope] in scope.menuWorld.playerNameAndRace.name },
            shownGearStats: { [unowned scope] in scope.combat.shownGearStats },
            readiedScrolls: { [unowned scope] in scope.magic.playerHands.readiedScrolls },
            bar: { [unowned scope] in scope.menuScreensWorld.itemMenuBar },
            marksTheft: { [unowned scope] in scope.crime.marksTheft(of: $0, value: $1, in: $2) }
        )
    }

    func makeMenuScreenCoordinators() -> MenuScreenCoordinators {
        let (mode, movies, hud, world) = (
            scope.menuMode, scope.swfMovies, scope.hud, scope.menuScreensWorld
        )
        return MenuScreenCoordinators(
            sleepWait: SleepWaitMenuCoordinator(
                menuMode: mode,
                movies: movies,
                hud: hud,
                world: world
            ),
            tween: TweenMenuCoordinator(menuMode: mode, movies: movies, hud: hud, world: world),
            training: TrainingMenuCoordinator(
                menuMode: mode,
                movies: movies,
                hud: hud,
                world: world
            ),
            book: makeBookMenu(),
            tutorial: TutorialMenuCoordinator(
                menuMode: mode,
                movies: movies,
                hud: hud,
                world: world
            ),
            magic: MagicMenuCoordinator(
                menuMode: mode, movies: movies, hud: hud, world: world,
                itemPreview: makeItemPreview(.magic)
            ),
            gift: GiftMenuCoordinator(
                menuMode: mode, movies: movies, hud: hud, world: world,
                itemPreview: makeItemPreview(.items)
            ),
            crafting: CraftingMenuCoordinator(
                menuMode: mode, movies: movies, hud: hud, world: world,
                itemPreview: makeItemPreview(.crafting)
            ),
            textEntry: TextEntryMenuCoordinator(
                menuMode: mode,
                movies: movies,
                hud: hud,
                world: world
            ),
            creationClub: CreationClubMenuCoordinator(
                menuMode: mode, movies: movies, hud: hud, world: world
            ),
            mapMovie: MapMenuMovieScreen(map: scope.mapMenu, movies: movies, hud: hud, world: world)
        )
    }

    func makeSequenceDoors() -> SequenceDoorCoordinator {
        let doors = SequenceDoorCoordinator(
            world: scope.objectAnimationWorld, viewer: { [unowned scope] in scope.billboardViewer }
        )
        doors.isEnabled = scope.objectBehaviors.isEnabled
        return doors
    }

    func makeNodeControllers() -> NodeControllerCoordinator {
        let nodes = NodeControllerCoordinator(world: scope.objectAnimationWorld)
        nodes.isEnabled = scope.objectBehaviors.isEnabled
        return nodes
    }

    func makeMenuWorld() -> MenuWorldAdapter {
        let adapter = MenuWorldAdapter(game: scope.ports, now: { Date() })
        adapter.state.terminateApp = { NSApplication.shared.terminate(nil) }
        adapter.state.applyViewBindings = { [unowned scope] in
            (scope.hostView as? GameMetalView)?.bindings = $0
        }
        return adapter
    }

    func makeAgentWorld() -> AgentWorldAdapter {
        let adapter = AgentWorldAdapter(game: scope.ports, now: { Date() })
        adapter.terminateApp = { NSApplication.shared.terminate(nil) }
        return adapter
    }

    func makeBenchmarkWorld() -> BenchmarkWorldAdapter {
        let adapter = BenchmarkWorldAdapter(
            game: scope.ports, stage: scope.stage,
            mediaClock: { CACurrentMediaTime() }, wallClock: { Date() }
        )
        adapter.view = BenchmarkViewSurface(view: scope.hostView)
        return adapter
    }

    func makeScriptWorld() -> ScriptWorldAdapter {
        let adapter = ScriptWorldAdapter(game: scope.ports, stage: scope.stage)
        adapter.state.weather = { [unowned scope] in scope.gameSession?.weather }
        return adapter
    }

    func makePlayerWorld() -> PlayerWorldAdapter {
        let adapter = PlayerWorldAdapter(game: scope.ports, stage: scope.stage)
        adapter.state.locomotion = { [unowned scope] in scope.gameSession?.locomotion }
        adapter.state
            .firstPersonRig = { [unowned scope] in scope.gameSession?.playerFirstPersonRig }
        adapter.state.playerFace = { [unowned scope] in scope.gameSession?.playerBody?.face }
        return adapter
    }

    func makeNPCAnimation() -> NPCAnimationCoordinator {
        let coordinator = NPCAnimationCoordinator(world: scope.aiWorld.worlds)
        coordinator.actorPlayback = { [unowned scope] in scope.actorPlayback(for: $0) }
        return coordinator
    }

    func makeIdles() -> IdleCoordinator {
        let idleWorld = scope.idleWorld
        let coordinator = IdleCoordinator(world: idleWorld, data: idleWorld.sessionData())
        coordinator.actorPlayback = { [unowned scope] in scope.actorPlayback(for: $0) }
        coordinator.idleStarted = { [unowned scope] editorID in
            guard let motion = scope.gameSession?.motion else { return }
            motion.isCartView = SeatedLook.cartView(after: editorID, was: motion.isCartView)
        }
        return coordinator
    }

    func makeObjectAnimationWorld() -> ObjectAnimationWorldAdapter {
        let adapter = ObjectAnimationWorldAdapter(game: scope.ports, stage: scope.stage)
        adapter.animatedObjects = { [unowned scope] in
            scope.streamer.props.residentAnimatedObjects()
        }
        adapter.sequenceDoors = { [unowned scope] in scope.streamer.props.residentSequenceDoors() }
        adapter.nodeAnimations = { [unowned scope] in
            scope.streamer.props.residentNodeAnimations()
        }
        adapter.attachedReferences = { [unowned scope] in
            scope.streamer.props.residentAttachedReferences()
        }
        return adapter
    }

    func makeEffectModelPoser() -> EffectModelPoser {
        let poser = EffectModelPoser(
            files: { [unowned scope] in scope.audioFileSystem },
            meshes: { [unowned scope] in scope.effects.meshes },
            graphs: scope.effectGraphs,
            viewer: { [unowned scope] in scope.billboardViewer },
            makePlayback: { SkinnedPosePlayback(skeleton: $0, pose: $1, models: [$2]) }
        )
        poser.isEnabled = scope.objectBehaviors.isEnabled
        return poser
    }

    func makeActorGraphs() -> ActorGraphCoordinator {
        let coordinator = ActorGraphCoordinator(
            world: scope.actorGraphWorld, files: { [unowned scope] in scope.audioFileSystem }
        )
        coordinator.actorPlayback = { [unowned scope] in scope.actorPlayback(for: $0) }
        guard scope.stage != nil, scope.audioFileSystem != nil else { return coordinator }
        let store = scope.playerSettingsStore
        coordinator.load(settings: store)
        // The launcher page writes the same settings while a session runs.
        store.observe { [weak coordinator, weak store] id in
            guard let store, ActorGraphWorldAdapter.settings.contains(id) else { return }
            coordinator?.load(settings: store)
        }
        return coordinator
    }

    func makeScenes() -> SceneCoordinator {
        SceneCoordinator(
            dialogue: scope.dialogue,
            world: scope.storyWorld,
            catalog: scope.worldData.flatMap { data in
                data.storyData.scenes.flatMap { store in
                    data.questStore.map { quests in
                        SceneCatalog(
                            store: store, resolver: quests.resolver,
                            conversationQuests: quests.conversationQuests
                        )
                    }
                }
            } ?? .empty,
            conversationGap: scope.dialogue.speechTimers.conversationGap
        )
    }

    func makeStoryManager() -> StoryManagerCoordinator {
        StoryManagerCoordinator(
            world: scope.storyWorld,
            social: SocialEventCoordinator(
                world: scope.storyWorld.socialWorlds,
                settings: (scope.worldData?.storyData.social ?? .documentedDefaults)
                    .applying(scope.services.headTrackingINI)
            ),
            story: scope.worldData?.storyData.storyManager
        )
    }

    /// Debris and effects age by the simulation clock, so a stepped frame ages them by one frame.
    func makeEffectsWorld() -> EffectsWorldAdapter {
        EffectsWorldAdapter(
            game: scope.ports,
            stage: scope.stage,
            now: scope.simulationClock.dateNow
        )
    }

    func makeHazardWorld() -> HazardWorldAdapter {
        var dependencies = HazardWorldDependencies(
            hazards: { [unowned scope] in scope.hazards },
            combat: scope.combat,
            magic: { [unowned scope] in scope.magic },
            spellHits: { [unowned scope] in scope.magicWorld },
            gameSession: { [unowned scope] in scope.gameSession },
            now: scope.simulationClock.dateNow,
            projectileProfile: { [unowned scope] key in
                scope.effects.records.loadOrderFormID(key)
                    .flatMap { scope.combat.items?.projectileProfile($0) }
            }
        )
        dependencies.actorCause = { [unowned scope] in scope.scripts.bridge?.actorCause(of: $0) }
        dependencies.isHostile = { [unowned scope] actor, creator in
            SpellFoes(
                combat: scope.combat, factions: scope.factions, packages: scope.packages
            ).isHostile(actor, to: creator)
        }
        return HazardWorldAdapter(dependencies, stage: scope.stage)
    }

    func makeTrapControl() -> TrapControlAdapter {
        TrapControlAdapter(
            TrapControlDependencies(streamer: { [unowned scope] in scope.streamer }),
            stage: scope.stage
        )
    }

    func makeFactionWorld() -> FactionWorldAdapter {
        FactionWorldAdapter(FactionWorldDependencies(
            factions: { [unowned scope] in scope.factions },
            perception: { [unowned scope] in scope.perception },
            magic: { [unowned scope] in scope.magic },
            combat: { [unowned scope] in scope.combat },
            actorValues: { [unowned scope] in scope.actorValues },
            packages: { [unowned scope] in scope.packages },
            clock: { [unowned scope] in scope.gameSession?.gameClock },
            actors: scope.actorWorld,
            streamer: { [unowned scope] in scope.streamer }
        ))
    }
}

extension GameSessionScopeFactories: GameSessionParts {
    func makePorts() -> any SessionPortSet {
        SessionPorts(scope: scope)
    }

    func build(over stage: SessionStage) {
        GameSessionScopeBuild(scope: scope).build(over: stage)
    }
}
