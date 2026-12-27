// `hkx <key>`: fetch one Havok packfile through the VFS and dump its
// container inventory — header layout, section table, class-name table, and
// the fixup-derived object list. Same parser the engine uses, so a
// parse failure here reproduces what later animation/skeleton loading sees.

import Foundation
import OpenSkyBehavior
import OpenSkyCLIArguments
import OpenSkyFormatsAnimation
import OpenSkyGameData

enum HKXCommand {
    /// First N objects listed verbatim; the rest collapse into a truncation
    /// note so a big packfile stays greppable, not a wall of offsets.
    private static let objectListLimit = 8
    /// Same idea for the census name inventories, which run to hundreds of
    /// entries on the master behavior graph.
    private static let nameListLimit = 12

    static func run(context: CLIContext, arguments: HKXArguments) throws {
        let key = arguments.asset.path
        if !arguments.raise.isEmpty {
            try printRaise(key, arguments: arguments, fileSystem: context.makeFileSystem())
            return
        }
        let file: HKXFile
        do {
            file = try HKXFile(data: context.makeFileSystem().contents(forPath: key))
        } catch {
            throw CLIError.failure("cannot parse \(key): \(String(describing: error))")
        }

        if arguments.blenders {
            try HKXBlenderDump.print(file: file)
            return
        }
        if let text = arguments.bindings {
            try HKXBlenderDump.printBindings(file: file, containing: text)
            return
        }
        if let text = arguments.transitions {
            try printTransitions(file, containing: text)
            return
        }
        printHeader(file)
        printSections(file)
        printClassNames(file)
        printObjects(file)
        printCensus(file)
        HKXCharacterDump.print(file: file)
        HKXTopologyDump.print(file: file)
    }

    /// One line per step: the event, whether the graph took it, the active states, and
    /// the events the graph fired after it.
    private static func printRaise(
        _ key: String, arguments: HKXArguments, fileSystem: VirtualFileSystem
    ) throws {
        var variables: [String: Float] = [:]
        for entry in arguments.variables {
            let parts = entry.split(separator: "=")
            variables[String(parts[0])] = parts.last.flatMap { Float($0) }
        }
        let steps: [BehaviorEventProbe.Step]
        do {
            steps = try BehaviorEventProbe.run(
                path: key, events: arguments.raise, variables: variables,
                updatesPerEvent: arguments.updates ?? BehaviorEventProbe.defaultUpdates,
                fileSystem: fileSystem
            )
        } catch {
            throw CLIError.failure("cannot step \(key): \(String(describing: error))")
        }
        for step in steps {
            let taken = step.accepted ? "" : " (not declared)"
            print("== \(step.event ?? "idle")\(taken)")
            for state in step.states {
                print("  state \(state)")
            }
            if let tag = step.stateTag {
                let names = step.stateTagNames.joined(separator: ", ")
                print("  iState tag: \(tag)\(names.isEmpty ? "" : " (\(names))")")
            }
            for clip in step.synchronizedClips {
                print("  paired clip \(clip)")
            }
            let counts = Dictionary(step.fired.map { ($0, 1) }, uniquingKeysWith: +)
            let fired = counts.keys.sorted().map { name in
                let count = counts[name, default: 1]
                return count > 1 ? "\(name) x\(count)" : name
            }
            print("  fired: \(fired.isEmpty ? "none" : fired.joined(separator: ", "))")
        }
    }

    /// The graph's own transitions only; a referenced behaviour file is its own file.
    private static func printTransitions(_ file: HKXFile, containing text: String) throws {
        let graph = try HKXObjectGraph(file: file)
        let wanted = text.lowercased()
        for (event, states) in BehaviorEventClipIndex.transitionEvents(in: graph)
            where wanted.isEmpty || event.contains(wanted)
        {
            print("\(event) -> \(states.joined(separator: ", "))")
        }
    }

    /// Behavior census: the same role, variable, event, and
    /// referenced-file fields the env-gated sweep reports, for one file, so any
    /// behavior file is inspectable without the test suite. A census failure is
    /// a warning: the container-level dump above still stands on its own.
    private static func printCensus(_ file: HKXFile) {
        let census: HKBBehaviorCensus
        do {
            census = try HKBBehaviorCensus.census(of: file)
        } catch {
            printError("[WARNING] census unavailable: \(String(describing: error))")
            return
        }
        print("role: \(census.role.rawValue)")
        if !census.rootVariantClassNames.isEmpty {
            print("root variants: \(census.rootVariantClassNames.joined(separator: ", "))")
        }
        if let name = census.graphName {
            let root = census.rootGeneratorClassName ?? "<unresolved>"
            print("behavior graph: \(name), root generator \(root)")
        }
        printNames("variables", census.variables.map { variable in
            variable.name
                .map { "\($0) : \(variable.type?.description ?? "raw \(variable.rawType)")" }
        })
        printNames("events", census.eventNames)
        let flagged = census.eventFlags.enumerated().compactMap { index, flags -> String? in
            guard flags != 0 else { return nil }
            let name = census.eventNames.indices.contains(index)
                ? census.eventNames[index] ?? "#\(index)" : "#\(index)"
            return "\(name)=0x\(String(flags, radix: 16))"
        }
        if !flagged.isEmpty {
            print("event flags: \(flagged.joined(separator: ", "))")
        }
        printNames("character properties", census.characterPropertyNames)
        printNames("content paths", census.contentPaths)
        printNames("referenced behaviors", census.referencedBehaviorFiles)
        printNames("referenced characters", census.referencedCharacterFiles)
        printNames("referenced animations", census.referencedAnimationFiles)
        if !census.unresolved.isEmpty {
            print("unresolved fields: \(census.unresolved.count)")
            for reference in census.unresolved.prefix(nameListLimit) {
                let offsetText = unsafe String(format: "%x", reference.objectOffset)
                print(
                    "  \(reference.field) at 0x"
                        + offsetText
                        + " — \(reference.miss.rawValue)"
                )
            }
        }
    }

    /// One inventory line: total plus the first `nameListLimit` names, so a
    /// graph with hundreds of variables stays greppable.
    private static func printNames(_ label: String, _ names: [String?]) {
        // Vanilla project files store empty strings for their content paths;
        // listing blank lines would read as a decode failure.
        let resolved = names.compactMap(\.self).filter { !$0.isEmpty }
        guard !names.isEmpty else { return }
        print("\(label): \(names.count)")
        for name in resolved.prefix(nameListLimit) {
            print("  \(name)")
        }
        let hidden = resolved.count - min(resolved.count, nameListLimit)
        if hidden > 0 {
            print("  ... \(hidden) more")
        }
    }

    private static func printNames(_ label: String, _ names: [String]) {
        printNames(label, names.map { Optional($0) })
    }

    /// Header line + root-class resolution (unresolved -> stderr warning, not
    /// a hard failure: malformed contents pointer still leaves the file
    /// inspectable).
    private static func printHeader(_ file: HKXFile) {
        let header = file.header
        let rootClass = file.rootClassName?.name ?? "<unresolved>"
        print(
            "[INFO] \(header.versionString), fileVersion \(header.fileVersion), "
                + "\(header.pointerSize)-byte pointers, \(header.sectionCount) sections, "
                + "root class \(rootClass)"
        )
        if file.rootClassName == nil {
            printError(
                "[WARNING] root class name unresolved "
                    + "(contents offset \(file.header.contentsClassNameOffset))"
            )
        }
    }

    private static func printSections(_ file: HKXFile) {
        for (index, section) in file.sections.enumerated() {
            let head = section.header
            print(
                "section \(index): \(head.name) — data start \(head.dataStart), "
                    + "data size \(head.dataSize), fixups \(section.localFixups.count) local / "
                    + "\(section.globalFixups.count) global / "
                    + "\(section.virtualFixups.count) virtual"
            )
        }
    }

    private static func printClassNames(_ file: HKXFile) {
        print("class names: \(file.classNames.count)")
        for entry in file.classNames {
            print(unsafe "  0x\(String(format: "%08x", entry.signature)) \(entry.name)")
        }
    }

    /// Object summary: total, per-class histogram (count desc, name asc), then
    /// the first `objectListLimit` objects as offset/class rows.
    private static func printObjects(_ file: HKXFile) {
        let objects = file.objects
        print("objects: \(objects.count)")
        let histogram = Dictionary(grouping: objects) { $0.className ?? "<unresolved>" }
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
        for entry in histogram {
            print("  \(entry.name) \(entry.count)")
        }
        for object in objects.prefix(objectListLimit) {
            let name = object.className ?? "<unresolved>"
            print(unsafe "  offset 0x\(String(format: "%x", object.dataOffset)) \(name)")
        }
        let hidden = objects.count - min(objects.count, objectListLimit)
        if hidden > 0 {
            print("  ... \(hidden) more objects")
        }
    }
}
