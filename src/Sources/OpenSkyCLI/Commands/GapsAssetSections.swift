// The `gaps` sections over asset files: meshes, textures, animations, and sound. Each
// reads every archived file of its kind once, one at a time, so memory stays flat.

import Foundation
import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyPlayer
import OpenSkyProgression
import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorldInterface

extension GapsGatherer {
    var assets: GapsAssetSections {
        GapsAssetSections(fileSystem: fileSystem)
    }

    func animations() -> [GapSection] {
        AnimationSections(gatherer: self).sections()
    }
}

/// The sections read from asset files alone: meshes, textures, sound, and SWF tags.
struct GapsAssetSections {
    let fileSystem: VirtualFileSystem

    func meshes() -> [GapSection] {
        var census = NIFMeshGapCensus()
        let unread = forEachFile(suffixes: [".nif", ".btr", ".bto"]) { census.record(data: $1) }
        let note = "\(census.fileCount) meshes (.nif, .btr, .bto), \(unread) did not read"
        let shaderless = census.shaderlessShapes
        let shaderlessNames = GapCounts.ranked(shaderless.uses).prefix(8)
            .map { "\($0.name) \($0.count)" }.joined(separator: ", ")
        let shaderlessNote = "\(shaderless.total) shapes have no shader property and are "
            + "not drawn; most common names: \(shaderlessNames)"
        return [
            GapSection(
                title: "NIF block types", unit: "block types", counts: census.blockTypes,
                handled: NIFBlockTypes.handled.contains, usesUnit: "blocks",
                notes: [note, shaderlessNote]
            ),
            GapSection(
                title: "Lighting shader types", unit: "shader types", counts: census.lightingTypes,
                handled: NIFMeshGapCensus.readLightingTypes.contains, usesUnit: "shader blocks"
            ),
            GapSection(
                title: "Lighting shader flags", unit: "flags", counts: census.lightingFlags,
                handled: NIFMeshGapCensus.readLightingFlags.contains, usesUnit: "shader blocks",
                notes: ["done means a surface term or draw state depends on the flag"]
            ),
            GapSection(
                title: "Effect shader flags", unit: "flags", counts: census.effectFlags,
                handled: NIFMeshGapCensus.readEffectFlags.contains, usesUnit: "shader blocks"
            ),
            GapSection(
                title: "Mesh decode failures", unit: "failure kinds", failures: census.failures,
                usesUnit: "meshes", notes: [note]
            )
        ]
    }

    func textures() -> [GapSection] {
        var census = DDSGapCensus()
        var count = 0
        let unread = forEachFile(suffixes: [".dds"]) { _, data in
            count += 1
            census.record(data: data)
        }
        return [GapSection(
            title: "Texture variants", unit: "variants", counts: census.variants,
            handled: DDSGapCensus.isRead, usesUnit: "textures",
            notes: ["\(count) textures, \(unread) did not read"]
        )]
    }

    func audio() -> [GapSection] {
        var census = AudioGapCensus()
        var lips = GapCounts()
        let unread = forEachFile(suffixes: [".wav", ".xwm", ".fuz", ".lip"]) { path, data in
            if path.lowercased().hasSuffix(".lip") {
                lips.add(Self.lipVariant(data))
            } else if let lip = census.record(path: path, data: data) {
                lips.add(Self.lipVariant(lip))
            }
        }
        return [
            GapSection(
                title: "Sound file variants", unit: "variants", counts: census.variants,
                handled: AudioGapCensus.isRead, usesUnit: "files",
                notes: ["\(census.variants.total) sound files, \(unread) did not read"]
            ),
            GapSection(
                title: "Lip sync data", unit: "variants", counts: lips,
                handled: { $0 == Self.lipRead }, usesUnit: "lip files"
            )
        ]
    }

    func swfTags() -> GapSection {
        var census = SWFTagCensus()
        let unread = forEachFile(suffixes: [".swf"]) { census.record(data: $1) }
        let failed = GapCounts.ranked(census.failures.uses).map { "\($0.count) movies: \($0.name)" }
        return GapSection(
            title: "SWF tags", unit: "tag types", counts: census.tags,
            handled: SWFTagCensus.isHandled, usesUnit: "tags",
            notes: ["\(census.movieCount) movies, \(unread) did not read"] + failed
        )
    }

    /// Calls `body` with each archived file whose path ends in one of `suffixes`.
    /// Returns how many could not be read.
    func forEachFile(suffixes: [String], _ body: (String, Data) -> Void) -> Int {
        var unread = 0
        for entry in fileSystem.archiveEntries() {
            let path = entry.path.lowercased()
            guard suffixes.contains(where: path.hasSuffix) else { continue }
            guard let data = try? fileSystem.contents(forPath: entry.path) else {
                unread += 1
                continue
            }
            body(entry.path, data)
        }
        return unread
    }

    private static let lipRead = "lip reads"

    private static func lipVariant(_ data: Data) -> String {
        do {
            _ = try LIPFile(data: data)
            return lipRead
        } catch {
            return "fails: " + GapCounts.failureKind("\(error)")
        }
    }
}

extension GapsGatherer {
    /// The Havok classes, animation events, and graph variables the install's clips use.
    struct AnimationSections {
        /// How many silenced annotation texts the report names.
        static let silencedExamples = 40

        let gatherer: GapsGatherer

        func sections() -> [GapSection] {
            var census = HKXGapCensus()
            let unread = gatherer
                .assets.forEachFile(suffixes: [".hkx"]) { census.record(data: $1, path: $0) }
            let handledEvents = engineHandledEvents()
            let footsteps = footstepTags()
            let scripts = scriptAnimationCensus()
            let ownHandled = handledEvents.union(footsteps).union(census.hearing.heardEvents())
                .union(scripts.registeredEvents).union(effectGraphEvents(census.hearing))
            // A paired half's `2_` and `NPC` events act without the prefix.
            let handled = ownHandled.union(ownHandled.flatMap { name in
                SynchronizedClipEvents.prefixes.map { $0.lowercased() + name }
            })
            let boundVariables = Set(
                (CombatGraphNames.variables + CombatGraphNames.loopVariables
                    + LocomotionGraphNames.variables + LocomotionGraphNames.perspectiveVariables
                    + ActorStateGraphNames.inputs + ActorStateGraphNames.outputs
                    + ActorGraphState.allCases.map(\.variableName) + perkGraphVariables()
                    + DragonFlightGraphNames.variables)
                    .map { $0.lowercased() }
            )
            let note = "\(census.fileCount) .hkx files, \(unread) did not read, "
                + "\(census.failures.total) did not decode"
            return [
                GapSection(
                    title: "Havok classes", unit: "classes", counts: census.classes,
                    handled: HKXGapCensus.decoded.contains, usesUnit: "objects",
                    notes: [note] + GapCounts.ranked(census.failures.uses).prefix(5)
                        .map { "\($0.count) files: \($0.name)" }
                ),
                GapSection(
                    title: "Animation events", unit: "events", counts: census.annotations,
                    handled: {
                        handled.contains($0.lowercased())
                            || FootstepStore.isUnanswered(tag: $0, known: footsteps)
                    },
                    usesUnit: "clips",
                    notes: [
                        "done means engine code reacts to it, a script registers for it, "
                            + "a graph of the clip's own folder or of an effect art waits for it, "
                            + "or the game was seen to ignore it",
                        Self.silencedNote(census)
                    ]
                ),
                GapSection(
                    title: "Behavior graph variables", unit: "variables",
                    counts: census.graphVariables,
                    handled: { name in
                        boundVariables.contains(name.lowercased())
                            || scripts.writtenVariables.contains(name.lowercased())
                            || Self.role(of: name, census, scripts: scripts) != .engineInput
                    },
                    usesUnit: "graphs",
                    notes: Self.variableNotes(
                        census,
                        scripts: scripts,
                        boundVariables: boundVariables
                    )
                )
            ]
        }

        private static func silencedNote(_ census: HKXGapCensus) -> String {
            let silenced = census.hearing.silencedAnnotations().sorted()
            return "\(silenced.count) annotation texts no graph of their project declares, "
                + "so no listener hears them: "
                + silenced.prefix(silencedExamples).joined(separator: ", ")
        }

        /// How the done variables split: set by the engine, or one of the other roles.
        private static func variableNotes(
            _ census: HKXGapCensus, scripts: PapyrusAnimationCensus, boundVariables: Set<String>
        ) -> [String] {
            var counts: [String: Int] = [:]
            for name in census.graphVariables.uses.keys {
                let kind = role(of: name, census, scripts: scripts)
                if boundVariables.contains(name.lowercased()) {
                    counts["set by the engine", default: 0] += 1
                } else if scripts.writtenVariables.contains(name.lowercased()) {
                    counts["set by scripts", default: 0] += 1
                } else if kind != .engineInput {
                    counts[kind.rawValue, default: 0] += 1
                }
            }
            let order = ["set by the engine", "set by scripts"] + BehaviorVariableRole.allCases
                .filter { $0 != .engineInput }.map(\.rawValue)
            return [
                "done means engine code or a script sets it, or the engine need not: the graph "
                    + "computes it, authors it, or nothing reads it",
                order.map { "\(counts[$0] ?? 0) \($0)" }.joined(separator: ", ")
            ]
        }

        private static func role(
            of name: String, _ census: HKXGapCensus, scripts: PapyrusAnimationCensus
        ) -> BehaviorVariableRole {
            BehaviorVariableRoles.role(
                of: name,
                uses: census.variableUses[name] ?? [],
                isAuthored: census.authoredVariables.contains(name),
                isScriptRead: scripts.readVariables.contains(name.lowercased())
            )
        }

        /// The graph variables perk effects set, which the combat runtime writes.
        private func perkGraphVariables() -> [String] {
            var skipped = SkippedRecords()
            let perks = (try? gatherer.requirePlugins().decodeRecords(
                of: "PERK",
                skipped: &skipped
            ) {
                try Perk(record: $0, localized: $1)
            }) ?? []
            return Array(PerkGapCensus(perks: perks).graphVariables)
        }

        /// The animation events a script registers for; `OnAnimationEvent` handles them.
        private func scriptAnimationCensus() -> PapyrusAnimationCensus {
            let loader = PexScriptLoader(fileSystem: gatherer.fileSystem)
            let files = loader.scriptPaths().compactMap { try? loader.load($0) }
            return PapyrusAnimationCensus(files: files)
        }

        /// The events that take an animation object off its actor (`ANIO` `BNAM`).
        private func animationObjectUnloadEvents() -> [String] {
            var skipped = SkippedRecords()
            let objects = (try? gatherer.requirePlugins().decodeRecords(
                of: "ANIO",
                skipped: &skipped
            ) {
                try AnimatedObject(record: $0)
            }) ?? []
            return objects.compactMap(\.unloadEvent)
        }

        /// The events the graphs of `ARTO` and `ARMA` models wait for. An actor's events
        /// reach the graphs of the effects and armour addons on it
        /// (docs/skyrim/animation/effect-graphs.md).
        private func effectGraphEvents(_ hearing: HKXAnnotationHearing) -> Set<String> {
            var skipped = SkippedRecords()
            let arts = (try? gatherer.requirePlugins()
                .decodeRecords(of: "ARTO", skipped: &skipped) {
                    try ArtObject(record: $0)
                }) ?? []
            let addons = (try? gatherer.requirePlugins().decodeRecords(
                of: "ARMA",
                skipped: &skipped
            ) {
                try ArmorAddon(record: $0)
            }) ?? []
            let models = arts.compactMap(\.modelPath)
                + addons.flatMap { [$0.maleModelPath, $0.femaleModelPath].compactMap(\.self) }
            var projects = Set<String>()
            for model in Set(models.map { $0.lowercased() }) {
                let path = model.hasPrefix("meshes\\") ? model : "meshes\\" + model
                guard
                    let data = try? gatherer.fileSystem.contents(forPath: path),
                    let file = try? NIFFile(data: data),
                    let project = NIFBehaviorGraphExtraData.projectPath(in: file)
                else { continue }
                projects.insert(HKXAnnotationHearing.project(of: project))
            }
            return hearing.listenedEvents(inProjects: projects)
        }

        /// Footstep tags (`FSTP` `ANAM`): annotation events the footstep sounds answer.
        /// The events some OpenSky system reacts to, or the game was seen to ignore.
        private func engineHandledEvents() -> Set<String> {
            Set(
                (CombatGraphNames.observedEvents + ArcheryGraphNames.observedEvents
                    + ShoutGraphNames.observedEvents + SpellFireGraphNames.observedEvents
                    + RagdollGraphNames.handOffEvents + AnimationEventAction.handledEvents
                    + AnimationObjectEvent.handledEvents + animationObjectUnloadEvents()
                    + DragonFlightGraphNames.observedEvents
                    + [PairedAnimationCore.pairEnd, PairedAnimationCore.pairedStop]
                    + IgnoredAnimationEvents.names)
                    .map { $0.lowercased() }
            )
        }

        private func footstepTags() -> Set<String> {
            let store = FootstepStore(loadOrder: gatherer.plugins)
            return Set(store.footsteps.values.compactMap { $0.tag?.lowercased() })
        }

        func behavior() -> [GapSection] {
            let sweep = BehaviorGapSweep.run(fileSystem: gatherer.fileSystem)
            let tally = sweep.tally
            let missing = sweep.foldersWithoutSkeleton
            let note = "\(sweep.graphCount) graphs, \(sweep.eventsFired) events fired, "
                + "\(sweep.failures.count) files failed, "
                + "no skeleton: \(missing.isEmpty ? "none" : missing.joined(separator: ", "))"
            let bindings = tally.rankedUnappliedBindings.map { entry in
                (name: "binding not applied: \(entry.name)", count: entry.count)
            }
            let (clips, absent) = splitClips(
                tally.rankedUnresolvedClips, unlisted: sweep.unlistedClips
            )
            let matching = tally.rankedFeatureGaps.filter {
                BehaviorTally.Gap(rawValue: $0.name)?.matchesGame == true
            }
            let features = tally.rankedFeatureGaps.filter {
                BehaviorTally.Gap(rawValue: $0.name)?.matchesGame != true
            } + bindings + clips
            let unreached = sweep.unreachedClasses.map { entry in
                (name: "not reached: \(entry.name)", count: entry.count)
            }
            return [
                GapSection(
                    title: "Behavior node classes",
                    unit: "node classes",
                    done: sweep.doneClasses.count,
                    left: GapsGatherer.ranked(sweep.leftClasses + unreached),
                    usesUnit: "graph nodes",
                    notes: [
                        note, "done means reached by the sweep with no gap noted",
                        "not reached: no update reached it, so whether it works is unknown"
                    ]
                ),
                GapSection(
                    title: "Behavior features ignored",
                    unit: "features",
                    done: nil,
                    left: GapsGatherer.ranked(features),
                    usesUnit: "hits",
                    notes: tally.rankedGapTexts.map { "\($0.count)x \($0.name)" }
                        + absent + matching.map { "\($0.count)x \($0.name), as the game does" }
                )
            ]
        }

        /// Clips some archive holds a file of that name for, as rows, apart from clips
        /// no archive holds, or that the graph's character file does not list. The game cannot
        /// play those either, so they are notes, not gaps. Loose files are not listed, so a
        /// mod's loose clip stays a row.
        private func splitClips(
            _ clips: [(name: String, count: Int)], unlisted: Set<String>
        ) -> (rows: [(name: String, count: Int)], absent: [String]) {
            let files = Set(gatherer.fileSystem.archiveEntries().map { Self.fileName($0.path) })
            let listed = clips.filter { !unlisted.contains(Self.fileName($0.name)) }
            let found = listed.filter { files.contains(Self.fileName($0.name)) }
            let rows = found.map { (name: "clip not found: \($0.name)", count: $0.count) }
            var notes: [String] = []
            if clips.count > listed.count {
                let unlisted = clips.count - listed.count
                notes.append(
                    "\(unlisted) clip names are not in their character's list, "
                        + "so the game plays nothing for them"
                )
            }
            if listed.count > found.count {
                notes
                    .append(
                        "\(listed.count - found.count) clip names point at files no archive holds"
                    )
            }
            return (rows, notes)
        }

        private static func fileName(_ path: String) -> String {
            String(path.lowercased().split(whereSeparator: { $0 == "\\" || $0 == "/" }).last ?? "")
        }
    }
}
