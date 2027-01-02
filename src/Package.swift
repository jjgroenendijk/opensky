// swift-tools-version: 6.2
// The engine, one module per layer, by The Modular Architecture
// (docs/opensky/tools/modules.md). Modules are declared bottom-up: a module depends only
// on earlier ones, and a feature depends on another feature's interface only.
// The helpers below stop the manifest from loading when a rule breaks.

import PackageDescription

/// The same language settings as config/Build/Base.xcconfig. Change both together.
let languageSettings: [SwiftSetting] = [
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .strictMemorySafety(),
    .treatAllWarnings(as: .error)
]

/// Test code keeps the nonisolated default of the Xcode test bundles.
let testSettings = languageSettings

/// Library code keeps the engine's main-actor default, so moving a file between
/// modules never changes its isolation.
let librarySettings = testSettings + [.defaultIsolation(MainActor.self)]

// MARK: - Module helpers

/// Products of external packages (docs/opensky/decisions/), keyed by product name. They sit
/// below every module.
let externalProducts = ["ArgumentParser": "swift-argument-parser"]
    .merging(["HeapModule", "DequeModule"].map { ($0, "swift-collections") }) { $1 }

/// C libraries that are built for the Mac only. On iOS the code above them goes without
/// (docs/opensky/decisions/ios-app.md).
let macOnlyLibraries: Set = ["CASTCEncoder"]

/// Every declared module, in declaration order. The layering checks read it.
nonisolated(unsafe) var declared: [String] = externalProducts.keys.sorted()
/// Feature implementations. Nothing but the composition roots may depend on one.
nonisolated(unsafe) var featureImplementations: Set<String> = []
/// Targets the umbrella products export.
nonisolated(unsafe) var libraryTargets: [String] = []
nonisolated(unsafe) var testingTargets: [String] = []
nonisolated(unsafe) var fixtureTargets: [String] = []

/// Rejects a dependency on a module declared later (the same layer or above), on a
/// feature implementation other than `own`, and on a fixtures library other than
/// `own`'s. Only a test-side library (`testing`) may depend on a testing library.
func checked(
    _ module: String,
    _ dependencies: [String],
    own: String? = nil,
    testing: Bool = false
) -> [Target.Dependency] {
    for dependency in dependencies {
        precondition(
            declared.contains(dependency),
            "\(module) depends on \(dependency), which is not declared below it"
        )
        precondition(
            dependency == own || !featureImplementations.contains(dependency),
            "\(module) depends on the feature implementation \(dependency); use its interface"
        )
        precondition(
            testing || !testingTargets.contains(dependency),
            "\(module) depends on the testing library \(dependency); only tests may"
        )
        precondition(
            dependency == own.map { "\($0)Fixtures" } || !fixtureTargets.contains(dependency),
            "\(module) depends on \(dependency); only that feature's tests may"
        )
    }
    return dependencies.map { dependency in
        externalProducts[dependency].map { .product(name: dependency, package: $0) }
            ?? .target(
                name: dependency,
                condition: macOnlyLibraries.contains(dependency)
                    ? .when(platforms: [.macOS]) : nil
            )
    }
}

func testTarget(_ name: String, dependencies: [String]) -> Target {
    .testTarget(
        name: name,
        dependencies: dependencies.map { .target(name: $0) },
        swiftSettings: testSettings
    )
}

/// Test targets wait until every library is declared, because a test may link a
/// testing library that sits above the module under test (`OpenSkyEngineTesting` over
/// `OpenSkyGameDataTests`). Order inside the package graph does not matter to SwiftPM.
nonisolated(unsafe) var deferredTests: [Target] = []
func deferTests(_ name: String, dependencies: [String]) {
    deferredTests.append(testTarget(name, dependencies: dependencies))
}

/// A foundation module: a library with a stable public API that every module above
/// may import directly. No interface split. `tests` adds `<name>Tests`.
func foundation(
    _ name: String,
    dependencies: [String] = [],
    exclude: [String] = [],
    swiftSettings extraSettings: [SwiftSetting] = [],
    tests: [String]? = nil
) -> [Target] {
    let library = Target.target(
        name: name,
        dependencies: checked(name, dependencies),
        exclude: exclude,
        swiftSettings: librarySettings + extraSettings
    )
    declared.append(name)
    libraryTargets.append(name)
    if let tests {
        deferTests("\(name)Tests", dependencies: [name] + tests)
    }
    return [library]
}

/// Fakes and fixtures other modules' tests share: `Tests/<name>/`. It depends on
/// interfaces, lower modules, and other testing libraries, never on a feature
/// implementation, so any test may link it.
func testing(_ name: String, dependencies: [String]) -> [Target] {
    let target = Target.target(
        name: name,
        dependencies: checked(name, dependencies, testing: true),
        path: "Tests/\(name)",
        swiftSettings: testSettings
    )
    declared.append(name)
    testingTargets.append(name)
    return [target]
}

/// Fixtures that build `feature`'s own implementation: `Tests/<feature>Fixtures/`.
/// Only `<feature>Tests` and the Xcode test bundles link it, so no other feature's
/// tests reach that implementation through it.
func fixtures(_ feature: String, dependencies: [String]) -> [Target] {
    let name = "\(feature)Fixtures"
    let target = Target.target(
        name: name,
        dependencies: checked(name, dependencies, own: feature, testing: true),
        path: "Tests/\(name)",
        swiftSettings: testSettings
    )
    declared.append(name)
    fixtureTargets.append(name)
    return [target]
}

/// A feature's interface, declared before its implementation because a feature
/// declared earlier needs it. `feature(name, ...)` later finds it and depends on it.
func interface(_ feature: String, dependencies: [String]) -> [Target] {
    let name = "\(feature)Interface"
    let target = Target.target(
        name: name,
        dependencies: checked(name, dependencies),
        swiftSettings: librarySettings
    )
    declared.append(name)
    libraryTargets.append(name)
    return [target]
}

/// A feature module: `<name>` (the implementation), plus `<name>Interface` and
/// `<name>Tests` when the matching argument is non-nil. An interface declared
/// earlier with `interface(_:dependencies:)` is reused.
func feature(
    _ name: String,
    dependencies: [String] = [],
    interface: [String]? = nil,
    swiftSettings extraSettings: [SwiftSetting] = [],
    tests: [String]? = nil
) -> [Target] {
    var targets: [Target] = []
    let interfaceName = "\(name)Interface"
    if let interface {
        targets.append(.target(
            name: interfaceName,
            dependencies: checked(interfaceName, interface),
            swiftSettings: librarySettings + extraSettings
        ))
        declared.append(interfaceName)
        libraryTargets.append(interfaceName)
    }
    let ownInterface = interface != nil || declared.contains(interfaceName) ? [interfaceName] : []
    targets.append(.target(
        name: name,
        dependencies: checked(name, ownInterface + dependencies),
        swiftSettings: librarySettings + extraSettings
    ))
    declared.append(name)
    libraryTargets.append(name)
    featureImplementations.insert(name)
    if let tests {
        deferTests("\(name)Tests", dependencies: [name] + tests)
    }
    return targets
}

/// A domain of the world feature: a module below `OpenSkyWorld` that may use lower
/// modules, feature interfaces, and earlier domains. Only the world feature, later
/// domains, and the composition roots may depend on one (module-graph rule 9).
func domain(_ name: String, dependencies: [String], tests: [String]) -> [Target] {
    foundation(name, dependencies: dependencies, tests: tests)
}

/// A module the composition roots share, for code both the app and OpenSkyCLI
/// need that names feature implementations. It may depend on implementations, and
/// no module may depend on it. `tests` adds `<name>Tests`.
func composition(_ name: String, dependencies: [String], tests: [String]? = nil) -> [Target] {
    for dependency in dependencies {
        precondition(
            declared.contains(dependency),
            "\(name) depends on \(dependency), which is not declared below it"
        )
        precondition(
            !testingTargets.contains(dependency),
            "\(name) depends on the testing library \(dependency); only tests may"
        )
    }
    let library = Target.target(
        name: name,
        dependencies: dependencies.map { .target(name: $0) },
        swiftSettings: librarySettings
    )
    declared.append(name)
    libraryTargets.append(name)
    featureImplementations.insert(name)
    if let tests {
        deferTests("\(name)Tests", dependencies: [name] + tests)
    }
    return [library]
}

// MARK: - Modules, bottom-up

/// The structs shared with Metal. The shaders in Sources/OpenSkyShaders include the same header.
let shaderTypes = Target.target(name: "OpenSkyShaderTypes", publicHeadersPath: ".")
/// The vendored astcenc (make bootstrap), a static library behind a C shim. The
/// target carries the link flags (docs/opensky/decisions/astcenc.md).
let astcenc = Context.packageDirectory + "/.vendor/astcenc"
let castcencoder = Target.target(
    name: "CASTCEncoder",
    cxxSettings: [.unsafeFlags(["-I\(astcenc)/include"])],
    linkerSettings: [
        .unsafeFlags(["-L\(astcenc)/lib"]),
        .linkedLibrary("astcenc"),
        .linkedLibrary("c++")
    ]
)
declared += ["OpenSkyShaderTypes", "CASTCEncoder"]

var targets: [Target] = [shaderTypes, castcencoder]

// The Swift Testing tags a test target links when it tags its tests.
targets += testing("OpenSkyTagsTesting", dependencies: [])

// Foundation

// Formats: a core of binary readers, compression, geometry values, archives and
// string tables, then one module per format family. A family depends only on the
// core, so a parser change rebuilds one family and the modules that use it.
targets += foundation("OpenSkyFormatsCore", tests: ["OpenSkyTagsTesting", "OpenSkyFormatsTesting"])
/// CPU loops such as the chargen face paint and the Papyrus interpreter run up to 100
/// times slower unoptimized, so Debug builds them optimized too.
let optimizedInDebug: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]
targets += foundation("OpenSkyImageKernels", swiftSettings: optimizedInDebug)
// The Metal shaders: SwiftPM compiles the `.metal` files into the bundle's `default.metallib`.
targets += foundation("OpenSkyShaders", tests: ["OpenSkyTagsTesting"])
let formatFamilies = ["ESM", "Mesh", "Animation", "Audio", "PEX", "SWF", "ESS"]
for family in formatFamilies {
    let module = "OpenSkyFormats\(family)"
    let kernels = family == "Mesh" ? ["OpenSkyImageKernels"] : []
    // The PEX tests reach the core only through the testing library.
    let core = family == "PEX" ? [] : ["OpenSkyFormatsCore"]
    targets += foundation(
        module,
        dependencies: ["OpenSkyFormatsCore"] + kernels,
        tests: ["OpenSkyTagsTesting", "OpenSkyFormatsTesting"] + core + kernels
    )
}

// Byte builders and fixtures for every format family in one library, so a parser
// test links one target. The families stay apart in Sources/.
targets += testing(
    "OpenSkyFormatsTesting",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsAnimation", "OpenSkyFormatsPEX", "OpenSkyFormatsSWF"
    ]
)

targets += foundation(
    "OpenSkyGameData",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM"
    ],
    tests: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsTesting", "OpenSkyEngineTesting"
    ]
)
targets += foundation(
    "OpenSkyBehavior",
    dependencies: ["OpenSkyFormatsCore", "OpenSkyFormatsAnimation", "OpenSkyGameData"],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsCore", "OpenSkyFormatsAnimation",
        "OpenSkyFormatsTesting",
        "OpenSkyFormatsMesh", "OpenSkyGameData"
    ]
)

// The asset cache folder: entries, staleness, and the size limit. Loaders above
// it read converted assets from it (docs/opensky/core/asset-cache.md). Each format's
// converter and decoder live with the module that owns the format.
targets += foundation(
    "OpenSkyAssetCache",
    dependencies: ["OpenSkyFormatsCore", "OpenSkyGameData"],
    tests: ["OpenSkyFormatsCore", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyFormatsTesting"]
)
targets += foundation(
    "OpenSkyLaunch",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData"
    ],
    tests: ["OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyFormatsTesting"]
)
// Memory footprint and the frame profile recordings in SQLite
// (docs/opensky/tools/frame-profiler.md).
targets += foundation(
    "OpenSkyDiagnostics", dependencies: ["OpenSkyFormatsCore"], tests: ["OpenSkyFormatsCore"]
)
// The agent control protocol, socket, and router; the app and openskycli both link it.
targets += foundation("OpenSkyAgentControl", dependencies: ["OpenSkyFormatsCore"], tests: [])
// The Windows reference game: its prefix, launch, batch file, and version check
// (docs/opensky/tools/reference-game.md). Developer tooling; the app shows it only once set up.
targets += foundation(
    "OpenSkyReference",
    dependencies: ["OpenSkyFormatsCore", "OpenSkyGameData", "OpenSkyAgentControl"],
    tests: ["OpenSkyFormatsTesting", "OpenSkyAgentControl"]
)
targets += foundation(
    "OpenSkyPhysics",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsAnimation",
        "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyAssetCache"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsTesting", "OpenSkyGameData"
    ]
)

targets += foundation(
    "OpenSkyAudio",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAudio", "OpenSkyGameData",
        "OpenSkyAssetCache"
    ],
    tests: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAudio", "OpenSkyGameData",
        "OpenSkyFormatsTesting", "OpenSkyAssetCache"
    ]
)

// Rendering: a Metal-free core and the GPU resources below the renderer, so a change
// to a pass does not rebuild terrain meshes or texture loading.
targets += foundation(
    "OpenSkyRenderCore",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyShaderTypes"
    ],
    tests: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsSWF",
        "OpenSkyFormatsTesting", "OpenSkyShaderTypes", "OpenSkyEngineTesting", "OpenSkyGameData"
    ]
)
targets += foundation(
    "OpenSkyRenderResources",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyShaderTypes",
        "OpenSkyAssetCache", "CASTCEncoder"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyAssetCache", "OpenSkyFormatsCore", "OpenSkyFormatsMesh",
        "OpenSkyFormatsTesting", "OpenSkyGameData", "OpenSkyShaderTypes",
        "OpenSkyEngineTesting"
    ]
)
targets += foundation(
    "OpenSkyRendering",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsSWF",
        "OpenSkyGameData", "OpenSkyShaderTypes", "OpenSkyShaders", "OpenSkyAssetCache",
        "OpenSkyRenderCore", "OpenSkyRenderResources"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyGameData", "OpenSkyShaderTypes", "OpenSkyFormatsTesting",
        "OpenSkyEngineTesting", "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyFormatsSWF"
    ]
)

targets += foundation(
    "OpenSkyWorldState",
    dependencies: ["OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData"],
    tests: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyFormatsTesting",
        "OpenSkyEngineTesting", "OpenSkyRenderCore"
    ]
)
targets += foundation(
    "OpenSkyConditions",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyWorldState"
    ]
)

// Fixtures over the engine foundation: game data, behavior, physics, rendering, and
// world state.
targets += testing(
    "OpenSkyEngineTesting",
    dependencies: [
        "OpenSkyFormatsTesting", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsAnimation",
        "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyPhysics",
        "OpenSkyRendering", "OpenSkyWorldState", "OpenSkyRenderCore", "OpenSkyFormatsSWF",
        "OpenSkyShaders"
    ]
)

// Features

// Every interface is declared ahead of the features, because a feature needs the
// values of interfaces whose implementations come later.
targets += interface(
    "OpenSkyActors",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyBehavior",
        "OpenSkyWorldState",
        "OpenSkyConditions"
    ]
)
targets += interface(
    "OpenSkyPerception",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyPhysics", "OpenSkyConditions"
    ]
)
targets += interface(
    "OpenSkyFactions",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyActorsInterface"
    ]
)
targets += interface(
    "OpenSkyProgression",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyActorsInterface"
    ]
)
targets += interface(
    "OpenSkyWorld",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyBehavior", "OpenSkyConditions", "OpenSkyFormatsAnimation", "OpenSkyFormatsMesh",
        "OpenSkyPhysics", "OpenSkyRenderCore", "OpenSkyShaderTypes"
    ]
)
targets += interface(
    "OpenSkyInventory",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyWorldState",
        "OpenSkyConditions",
        "OpenSkyFactionsInterface",
        "OpenSkyProgressionInterface",
        "OpenSkyWorldInterface"
    ]
)
targets += interface(
    "OpenSkyMagic",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyPhysics", "OpenSkyInventoryInterface",
        "OpenSkyActorsInterface",
        "OpenSkyProgressionInterface"
    ]
)
targets += interface(
    "OpenSkyCombat",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyPhysics",
        "OpenSkyActorsInterface",
        "OpenSkyAudio",
        "OpenSkyBehavior",
        "OpenSkyFormatsMesh",
        "OpenSkyPerceptionInterface",
        "OpenSkyWorldState",
        "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface"
    ]
)
targets += interface(
    "OpenSkyCrime",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyFactionsInterface", "OpenSkyInventoryInterface", "OpenSkyWorldInterface"
    ]
)
targets += interface(
    "OpenSkyQuests",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyWorldState",
        "OpenSkyConditions"
    ]
)
targets += interface(
    "OpenSkyDialogue",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions"
    ]
)
targets += interface(
    "OpenSkyScripting",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyGameData", "OpenSkyFormatsPEX", "OpenSkyFactionsInterface",
        "OpenSkyInventoryInterface", "OpenSkyPerceptionInterface", "OpenSkyWorldInterface"
    ]
)
targets += interface(
    "OpenSkyMenus",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyAudio",
        "OpenSkyConditions", "OpenSkyFormatsAudio", "OpenSkyFormatsSWF", "OpenSkyRendering",
        "OpenSkyWorldInterface", "OpenSkyRenderCore", "OpenSkyScriptingInterface"
    ]
)
targets += interface(
    "OpenSkySave",
    dependencies: [
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyWorldState",
        "OpenSkyScriptingInterface"
    ]
)

targets += feature(
    "OpenSkyActors",
    dependencies: ["OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState"],
    tests: [
        "OpenSkyActorsInterface", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyFactions",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState", "OpenSkyActorsInterface",
        "OpenSkyScriptingInterface"
    ],
    tests: [
        "OpenSkyFeaturesTesting", "OpenSkyFormatsTesting", "OpenSkyActorsInterface",
        "OpenSkyConditions", "OpenSkyFactionsFixtures",
        "OpenSkyFactionsInterface", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyScriptingInterface", "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyProgression",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyActorsInterface"
    ],
    tests: [
        "OpenSkyActorsInterface", "OpenSkyEngineTesting", "OpenSkyFeaturesTesting",
        "OpenSkyFormatsTesting", "OpenSkyConditions", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyProgressionFixtures", "OpenSkyProgressionInterface",
        "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyPerception",
    dependencies: ["OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyPhysics", "OpenSkyRenderCore"],
    tests: [
        "OpenSkyFeaturesTesting", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyShaderTypes",
        "OpenSkyRenderCore"
    ]
)
targets += feature(
    "OpenSkyMagic",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyPhysics", "OpenSkyActorsInterface",
        "OpenSkyProgressionInterface", "OpenSkyInventoryInterface", "OpenSkyQuestsInterface"
    ],
    tests: [
        "OpenSkyActorsInterface", "OpenSkyFeaturesTesting", "OpenSkyFormatsTesting",
        "OpenSkyConditions", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagicFixtures",
        "OpenSkyMagicInterface", "OpenSkyPhysics", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface", "OpenSkyWorldState"
    ]
)

targets += feature(
    "OpenSkyCrime",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyActorsInterface", "OpenSkyFactionsInterface",
        "OpenSkyInventoryInterface", "OpenSkyPerceptionInterface", "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyPerceptionInterface",
        "OpenSkyFeaturesTesting", "OpenSkyFormatsTesting", "OpenSkyEngineTesting",
        "OpenSkyActorsInterface", "OpenSkyConditions",
        "OpenSkyCrimeFixtures", "OpenSkyCrimeInterface", "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyInventory",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyFactionsInterface", "OpenSkyCrimeInterface", "OpenSkyMagicInterface",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyWorldInterface",
        "OpenSkyConditions"
    ],
    tests: [
        "OpenSkyFeaturesTesting", "OpenSkyFormatsTesting", "OpenSkyEngineTesting",
        "OpenSkyConditions", "OpenSkyCrimeInterface",
        "OpenSkyFactionsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyWorldInterface",
        "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyCombat",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAnimation", "OpenSkyFormatsMesh",
        "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyPhysics", "OpenSkyAudio", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyActorsInterface", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyPerceptionInterface", "OpenSkyProgressionInterface",
        "OpenSkyRenderCore", "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyFormatsTesting", "OpenSkyActorsInterface", "OpenSkyAudio", "OpenSkyBehavior",
        "OpenSkyCombatFixtures", "OpenSkyConditions",
        "OpenSkyCombatInterface", "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyProgressionInterface", "OpenSkyRenderCore", "OpenSkyWorldState",
        "OpenSkyEngineTesting", "OpenSkyWorldInterface"
    ]
)
targets += feature(
    "OpenSkyQuests",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldState",
        "OpenSkyConditions"
    ],
    tests: [
        "OpenSkyActorsInterface",
        "OpenSkyFormatsTesting", "OpenSkyEngineTesting", "OpenSkyConditions",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyQuestsInterface",
        "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyDialogue",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAudio", "OpenSkyGameData",
        "OpenSkyWorldState", "OpenSkyConditions", "OpenSkyQuestsInterface"
    ],
    tests: [
        "OpenSkyFormatsTesting", "OpenSkyEngineTesting", "OpenSkyConditions",
        "OpenSkyDialogueFixtures",
        "OpenSkyDialogueInterface", "OpenSkyFeaturesTesting", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyGameData",
        "OpenSkyQuestsInterface", "OpenSkyWorldState"
    ]
)
targets += feature(
    "OpenSkyScripting",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsPEX", "OpenSkyGameData",
        "OpenSkyWorldState", "OpenSkyConditions", "OpenSkyPhysics", "OpenSkyActorsInterface",
        "OpenSkyCombatInterface", "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyPerceptionInterface", "OpenSkyQuestsInterface", "OpenSkyWorldInterface",
        "DequeModule"
    ],
    swiftSettings: optimizedInDebug,
    tests: [
        "OpenSkyFormatsTesting", "OpenSkyActorsInterface", "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsPEX", "OpenSkyGameData",
        "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyPerceptionInterface", "OpenSkyPhysics",
        "OpenSkyEngineTesting", "OpenSkyFactionsInterface", "OpenSkyFeaturesTesting",
        "OpenSkyQuestsInterface",
        "OpenSkyScriptingFixtures",
        "OpenSkyScriptingInterface", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ]
)

// Fakes of the feature interfaces, one library for every feature's tests. It depends
// on interfaces only, so a test that links it builds no feature but its own.
targets += testing(
    "OpenSkyFeaturesTesting",
    dependencies: [
        "OpenSkyFormatsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyAudio", "OpenSkyPhysics", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyWorldInterface", "OpenSkyInventoryInterface",
        "OpenSkyActorsInterface", "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface", "OpenSkyMagicInterface", "OpenSkyPerceptionInterface",
        "OpenSkyQuestsInterface"
    ]
)

// The domains of the world feature, lowest first (docs/opensky/tools/modules.md).
targets += domain(
    "OpenSkyWorldConditionFunctions",
    dependencies: ["OpenSkyFormatsESM", "OpenSkyConditions", "OpenSkyWorldInterface"],
    tests: [
        "OpenSkyFeaturesTesting", "OpenSkyConditions", "OpenSkyFormatsESM",
        "OpenSkyWorldInterface"
    ]
)
targets += domain(
    "OpenSkyWeather",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyShaderTypes", "OpenSkyWorldState", "OpenSkyRenderCore",
        "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyRenderCore"
    ]
)
targets += domain(
    "OpenSkyNavigation",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyPhysics",
        "OpenSkyWorldInterface", "HeapModule", "OpenSkyRenderCore"
    ],
    tests: ["OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyWorldInterface"]
)
targets += domain(
    "OpenSkyTerrain",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyRendering",
        "OpenSkyAssetCache", "OpenSkyImageKernels", "OpenSkyRenderCore", "OpenSkyRenderResources"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting",
        "OpenSkyImageKernels", "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyGameData", "OpenSkyRendering", "OpenSkyRenderCore", "OpenSkyRenderResources",
        "OpenSkyNavigation"
    ]
)
targets += domain(
    "OpenSkyEffects",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyAudio", "OpenSkyRendering", "OpenSkyShaderTypes", "OpenSkyMagicInterface",
        "OpenSkyRenderCore",
        "OpenSkyRenderResources",
        "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyAudio",
        "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyMagicInterface", "OpenSkyRendering", "OpenSkyWorldInterface",
        "OpenSkyRenderCore", "OpenSkyFormatsCore", "OpenSkyFormatsMesh", "OpenSkyShaderTypes"
    ]
)
targets += domain(
    "OpenSkyCamera",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyConditions",
        "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyFormatsTesting", "OpenSkyConditions", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyWorldInterface",
        "OpenSkyWorldConditions"
    ]
)
targets += domain(
    "OpenSkyRuntimeState",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyAudio",
        "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyFeaturesTesting",
        "OpenSkyWorldTesting", "OpenSkyActorsInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyDialogueInterface", "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyPhysics",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyScriptingInterface",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldConditions"
    ]
)
targets += domain(
    "OpenSkyActorPresentation",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsAnimation", "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyPhysics",
        "OpenSkyRendering", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyWorldInterface", "OpenSkyCombatInterface", "OpenSkyWorldConditionFunctions",
        "OpenSkyRuntimeState", "OpenSkyRenderCore", "OpenSkyRenderResources"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting",
        "OpenSkyWorldTesting", "OpenSkyImageKernels", "OpenSkyBehavior",
        "OpenSkyConditions", "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyPhysics",
        "OpenSkyRendering", "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyNavigation", "OpenSkyRuntimeState"
    ]
)
targets += domain(
    "OpenSkyPlayer",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsAnimation", "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyPhysics",
        "OpenSkyRendering", "OpenSkyWorldInterface", "OpenSkyCombatInterface",
        "OpenSkyRenderCore", "OpenSkyRenderResources"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting",
        "OpenSkyBehavior", "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyPhysics",
        "OpenSkyRendering", "OpenSkyWorldInterface", "OpenSkyRenderCore",
        "OpenSkyRenderResources"
    ]
)
targets += domain(
    "OpenSkyObjectAnimation",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsAnimation", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyActorPresentation",
        "OpenSkyEffects", "OpenSkyRendering", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyBehavior",
        "OpenSkyFormatsAnimation", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyWorldInterface", "OpenSkyActorPresentation",
        "OpenSkyEffects", "OpenSkyGameData", "OpenSkyPlayer", "OpenSkyRendering",
        "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyTagsTesting"
    ]
)
targets += domain(
    "OpenSkyAIPackages",
    dependencies: [
        "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh",
        "OpenSkyGameData",
        "OpenSkyPhysics", "OpenSkyPlayer", "OpenSkyRenderCore", "OpenSkyWorldConditionFunctions",
        "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyFeaturesTesting",
        "OpenSkyWorldTesting", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyPhysics", "OpenSkyWorldInterface",
        "OpenSkyWorldState", "OpenSkyRenderCore", "OpenSkyNavigation", "OpenSkyPlayer",
        "OpenSkyWorldConditions"
    ]
)
targets += domain(
    "OpenSkyCells",
    dependencies: [
        "OpenSkyActorsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyFormatsAnimation", "OpenSkyImageKernels",
        "OpenSkyGameData", "OpenSkyAssetCache", "OpenSkyPhysics", "OpenSkyAudio",
        "OpenSkyRendering", "OpenSkyShaderTypes", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyWorldInterface", "OpenSkyCombatInterface", "OpenSkyCrimeInterface",
        "OpenSkyInventoryInterface", "OpenSkyPerceptionInterface", "OpenSkyWeather",
        "OpenSkyNavigation", "OpenSkyTerrain", "OpenSkyRuntimeState",
        "OpenSkyActorPresentation", "OpenSkyBehavior", "OpenSkyObjectAnimation",
        "OpenSkyPlayer", "OpenSkyAIPackages", "OpenSkyRenderCore", "OpenSkyRenderResources"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting",
        "OpenSkyWorldTesting", "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyPhysics", "OpenSkyRendering",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyNavigation", "OpenSkyTerrain",
        "OpenSkyActorPresentation", "OpenSkyObjectAnimation", "OpenSkyPlayer",
        "OpenSkyAIPackages", "OpenSkyRuntimeState"
    ]
)
// The whole-game condition set: every feature's functions in one registry. It
// names every feature, so it sits high; the modules below take a registry instead.
targets += domain(
    "OpenSkyWorldConditions",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyActorsInterface", "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyPerceptionInterface", "OpenSkyProgressionInterface", "OpenSkyQuestsInterface",
        "OpenSkyScriptingInterface", "OpenSkyWorldConditionFunctions", "OpenSkyGameData"
    ],
    tests: [
        "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyFeaturesTesting",
        "OpenSkyWorldTesting", "OpenSkyActorsInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyDialogueInterface", "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyPerceptionInterface", "OpenSkyQuestsInterface",
        "OpenSkyScriptingInterface", "OpenSkyWorldState", "OpenSkyWorldConditionFunctions"
    ]
)
targets += domain(
    "OpenSkyLoading",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyAssetCache",
        "OpenSkyConditions", "OpenSkyWorldConditions", "OpenSkyCells", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting",
        "OpenSkyConditions", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyPhysics",
        "OpenSkyWorldInterface", "OpenSkyAssetCache", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyPlayer", "OpenSkyCells"
    ]
)
// Fixtures over the world domains below OpenSkyWorld: cell scenes, actor visuals,
// and the standard condition registry.
targets += testing(
    "OpenSkyWorldTesting",
    dependencies: [
        "OpenSkyFormatsTesting", "OpenSkyFeaturesTesting", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyRendering", "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyAudio", "OpenSkyWorldConditions", "OpenSkyTerrain",
        "OpenSkyRuntimeState", "OpenSkyActorPresentation", "OpenSkyCells",
        "OpenSkyRenderResources", "OpenSkyWorldInterface"
    ]
)

targets += feature(
    "OpenSkyWorld",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAnimation",
        "OpenSkyGameData", "OpenSkyDiagnostics", "OpenSkyPhysics", "OpenSkyRendering",
        "OpenSkyAudio", "OpenSkyWorldState", "OpenSkyActorsInterface",
        "OpenSkyInventoryInterface", "OpenSkyAssetCache", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyWeather", "OpenSkyNavigation", "OpenSkyTerrain",
        "OpenSkyCamera", "OpenSkyRuntimeState", "OpenSkyActorPresentation",
        "OpenSkyObjectAnimation", "OpenSkyPlayer", "OpenSkyAIPackages", "OpenSkyCells",
        "OpenSkyLoading", "OpenSkyFormatsAudio", "OpenSkyFormatsMesh", "OpenSkyConditions"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyWorldConditions", "OpenSkyWeather", "OpenSkyNavigation",
        "OpenSkyTerrain", "OpenSkyRuntimeState", "OpenSkyActorPresentation", "OpenSkyPlayer",
        "OpenSkyAIPackages", "OpenSkyBehavior", "OpenSkyCells", "OpenSkyRenderCore",
        "OpenSkyRenderResources",
        "OpenSkyWorldTesting", "OpenSkyEngineTesting", "OpenSkyFormatsTesting", "OpenSkyAudio",
        "OpenSkyConditions", "OpenSkyFeaturesTesting", "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsSWF", "OpenSkyGameData",
        "OpenSkyActorsInterface", "OpenSkyInventoryInterface", "OpenSkyPhysics", "OpenSkyRendering",
        "OpenSkyShaderTypes", "OpenSkyWorldFixtures", "OpenSkyWorldInterface",
        "OpenSkyWorldState", "OpenSkyAssetCache"
    ]
)

targets += feature(
    "OpenSkySave",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsESS", "OpenSkyFormatsPEX",
        "OpenSkyGameData", "OpenSkyBehavior",
        "OpenSkyWorldState",
        "OpenSkyConditions", "OpenSkyActorsInterface", "OpenSkyCrimeInterface",
        "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyScriptingInterface",
        "OpenSkyWorldInterface"
    ],
    tests: [
        "OpenSkyFormatsTesting", "OpenSkyActorsInterface", "OpenSkyCrimeInterface",
        "OpenSkyConditions", "OpenSkyBehavior",
        "OpenSkyWorldInterface", "OpenSkyFactionsInterface", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsESS", "OpenSkyFormatsPEX", "OpenSkyGameData",
        "OpenSkyInventoryInterface",
        "OpenSkyDialogueInterface", "OpenSkyMagicInterface", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface", "OpenSkySaveFixtures", "OpenSkyScriptingInterface",
        "OpenSkyWorldState", "OpenSkyEngineTesting",
        "OpenSkySaveInterface"
    ]
)

targets += feature(
    "OpenSkyMenus",
    dependencies: [
        "OpenSkyAudio", "OpenSkyFormatsAudio", "OpenSkyConditions", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsSWF", "OpenSkyGameData", "OpenSkyRendering", "OpenSkyActorsInterface",
        "OpenSkyDialogueInterface", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface", "OpenSkyScriptingInterface", "OpenSkyWorldInterface",
        "OpenSkyRenderCore",
        "OpenSkyRenderResources",
        "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyTagsTesting", "OpenSkyAudio", "OpenSkyConditions",
        "OpenSkyDialogueInterface", "OpenSkyFormatsTesting",
        "OpenSkyActorsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyProgressionInterface",
        "OpenSkyFormatsSWF", "OpenSkyGameData", "OpenSkyQuestsInterface", "OpenSkyRendering",
        "OpenSkyScriptingInterface", "OpenSkyShaderTypes", "OpenSkyWorldInterface",
        "OpenSkyEngineTesting", "OpenSkyRenderCore", "OpenSkyMenusInterface",
        "OpenSkyWorldState"
    ]
)

// Fixtures that build one feature's implementation, for that feature's tests and the
// Xcode test bundles. Declared after every testing library they use.
targets += fixtures(
    "OpenSkyCombat",
    dependencies: [
        "OpenSkyActorsInterface", "OpenSkyBehavior", "OpenSkyCombat", "OpenSkyCombatInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyMagicInterface",
        "OpenSkyPhysics", "OpenSkyProgressionInterface", "OpenSkyWorldState",
        "OpenSkyPerceptionInterface", "OpenSkyWorldInterface"
    ]
)
targets += fixtures(
    "OpenSkyCrime",
    dependencies: [
        "OpenSkyCrime", "OpenSkyCrimeInterface", "OpenSkyFeaturesTesting", "OpenSkyFormatsESM",
        "OpenSkyInventoryInterface", "OpenSkyWorldState"
    ]
)
targets += fixtures(
    "OpenSkyDialogue",
    dependencies: [
        "OpenSkyConditions", "OpenSkyDialogue", "OpenSkyDialogueInterface",
        "OpenSkyFeaturesTesting", "OpenSkyQuestsInterface", "OpenSkyWorldState"
    ]
)
targets += fixtures(
    "OpenSkyFactions",
    dependencies: [
        "OpenSkyFactions", "OpenSkyFeaturesTesting", "OpenSkyGameData",
        "OpenSkyFactionsInterface"
    ]
)
targets += fixtures(
    "OpenSkyMagic",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagic",
        "OpenSkyMagicInterface", "OpenSkyFeaturesTesting", "OpenSkyPhysics",
        "OpenSkyProgressionInterface", "OpenSkyWorldState"
    ]
)
targets += fixtures(
    "OpenSkyProgression",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyProgression",
        "OpenSkyProgressionInterface"
    ]
)
targets += fixtures(
    "OpenSkySave",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkySave",
        "OpenSkyWorldState",
        "OpenSkySaveInterface"
    ]
)
targets += fixtures(
    "OpenSkyScripting",
    dependencies: [
        "OpenSkyFormatsTesting", "OpenSkyFormatsESM", "OpenSkyFormatsPEX", "OpenSkyGameData",
        "OpenSkyScripting", "OpenSkyScriptingInterface", "OpenSkyWorldInterface",
        "OpenSkyWorldState", "OpenSkyFeaturesTesting"
    ]
)
targets += fixtures(
    "OpenSkyWorld",
    dependencies: [
        "OpenSkyFormatsTesting", "OpenSkyAudio", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyPhysics", "OpenSkyRendering",
        "OpenSkyWorld", "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyEngineTesting",
        "OpenSkyWorldTesting", "OpenSkyRenderResources", "OpenSkyTerrain", "OpenSkyCells",
        "OpenSkyRenderCore"
    ]
)

// Composition: code the app and OpenSkyCLI share.
// The ports through which the session's adapters reach each feature, and the
// conformances of the feature types to them (docs/opensky/decisions/ports-and-adapters.md).
targets += interface(
    "OpenSkySession",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsAnimation",
        "OpenSkyGameData", "OpenSkyBehavior", "OpenSkyPhysics", "OpenSkyAgentControl",
        "OpenSkyRenderCore", "OpenSkyAudio", "OpenSkyWorldState", "OpenSkyConditions",
        "OpenSkyActorsInterface", "OpenSkyCombatInterface", "OpenSkyCrimeInterface",
        "OpenSkyDialogueInterface", "OpenSkyFactionsInterface", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyMenusInterface", "OpenSkyPerceptionInterface",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkySaveInterface",
        "OpenSkyScriptingInterface", "OpenSkyWorldInterface", "OpenSkyRendering",
        "OpenSkyRenderResources"
    ]
)

// Generated fakes of every session port (tools/fake-gen), for the adapter tests.
targets += testing(
    "OpenSkySessionTesting",
    dependencies: [
        "OpenSkyActorsInterface", "OpenSkyAgentControl", "OpenSkyAudio", "OpenSkyBehavior",
        "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyCrimeInterface",
        "OpenSkyDialogueInterface", "OpenSkyFactionsInterface", "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsSWF", "OpenSkyGameData",
        "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyMenusInterface", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyProgressionInterface", "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyRendering",
        "OpenSkySaveInterface", "OpenSkyScriptingInterface", "OpenSkySessionInterface",
        "OpenSkyWorldInterface", "OpenSkyWorldState"
    ]
)
targets += composition(
    "OpenSkySession",
    dependencies: [
        "OpenSkyFormatsESM", "OpenSkyFormatsSWF", "OpenSkyGameData", "OpenSkyConditions",
        "OpenSkyInventoryInterface", "OpenSkyProgressionInterface",
        "OpenSkyRenderCore", "OpenSkyRendering",
        "OpenSkyWorldState", "OpenSkySessionInterface", "OpenSkyActors", "OpenSkyCombat",
        "OpenSkyCrime", "OpenSkyDialogue", "OpenSkyFactions", "OpenSkyInventory",
        "OpenSkyMagic", "OpenSkyMenus", "OpenSkyPerception", "OpenSkyProgression",
        "OpenSkyQuests", "OpenSkyScripting", "OpenSkyWorld", "OpenSkyQuestsInterface",
        "OpenSkyWorldInterface", "OpenSkyWeather",
        "OpenSkyTerrain", "OpenSkyEffects", "OpenSkyCamera", "OpenSkyRuntimeState",
        "OpenSkyActorPresentation", "OpenSkyObjectAnimation", "OpenSkyPlayer",
        "OpenSkyAIPackages", "OpenSkyCells", "OpenSkyLoading", "OpenSkyAssetCache",
        "OpenSkyPhysics", "OpenSkyRenderResources", "OpenSkyShaders"
    ]
)

targets += composition(
    "OpenSkyPreview",
    dependencies: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyConditions", "OpenSkyRendering", "OpenSkyWorld", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyReference", "OpenSkyAgentControl",
        "OpenSkyWorldInterface",
        "OpenSkyWorldConditions", "OpenSkyWeather", "OpenSkyTerrain", "OpenSkyRuntimeState",
        "OpenSkyCells"
    ],
    tests: [
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyRendering",
        "OpenSkyFormatsTesting", "OpenSkyEngineTesting", "OpenSkyRenderCore"
    ]
)

// The world adapters (docs/opensky/decisions/ports-and-adapters.md): each answers one feature's
// world port from the session. Only the app and openskycli link them.
targets += composition(
    "OpenSkyAIAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface",
        "OpenSkyBehavior",
        "OpenSkyCells",
        "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface",
        "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyNavigation",
        "OpenSkyPerception",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface", "OpenSkyRenderCore",
        "OpenSkyRendering", "OpenSkyRuntimeState", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface",
        "OpenSkyWorld",
        "OpenSkyWorldConditions", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyCrimeInterface", "OpenSkyDialogueInterface",
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface",
        "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyEngineTesting", "OpenSkyFactionsInterface",
        "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsTesting", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyPerception",
        "OpenSkyPerceptionInterface",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyRenderCore",
        "OpenSkyRendering", "OpenSkyScriptingInterface", "OpenSkySessionInterface",
        "OpenSkySessionTesting",
        "OpenSkyPlayer", "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyActorAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActors",
        "OpenSkyActorsInterface", "OpenSkyAudio", "OpenSkyBehavior", "OpenSkyCamera",
        "OpenSkyCells", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyEffects", "OpenSkyFactions",
        "OpenSkyFactionsInterface", "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface",
        "OpenSkyMenusInterface", "OpenSkyNavigation", "OpenSkyObjectAnimation",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyRuntimeState", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface",
        "OpenSkyTerrain", "OpenSkyWorld", "OpenSkyWorldInterface", "OpenSkyWorldState",
        "OpenSkyWorldConditionFunctions", "OpenSkyWorldConditions"
    ],
    tests: [
        "OpenSkyCrimeInterface",
        "OpenSkyMagicInterface",
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface",
        "OpenSkyBehavior", "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyEngineTesting",
        "OpenSkyFormatsAnimation", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsTesting", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyObjectAnimation", "OpenSkyPhysics",
        "OpenSkyPlayer", "OpenSkyProgressionInterface", "OpenSkyQuestsInterface",
        "OpenSkyScriptingInterface",
        "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyRendering",
        "OpenSkySessionInterface", "OpenSkySessionTesting", "OpenSkyTagsTesting",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyAgentAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface",
        "OpenSkyAgentControl",
        "OpenSkyAudio", "OpenSkyBehavior",
        "OpenSkyCells", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyDiagnostics", "OpenSkyDialogueInterface", "OpenSkyEffects",
        "OpenSkyFactionsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsMesh", "OpenSkyFormatsSWF", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyLoading", "OpenSkyMagicInterface", "OpenSkyMenusInterface",
        "OpenSkyObjectAnimation",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyRendering",
        "OpenSkyRuntimeState", "OpenSkySaveInterface", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface",
        "OpenSkyWeather", "OpenSkyWorld", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyActorsInterface", "OpenSkyAgentControl", "OpenSkyAudio", "OpenSkyCombatInterface",
        "OpenSkyCrimeInterface", "OpenSkyDiagnostics",
        "OpenSkyConditions", "OpenSkyDialogueInterface", "OpenSkyEngineTesting",
        "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsTesting",
        "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyMenusInterface", "OpenSkyPhysics", "OpenSkyPlayer", "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering",
        "OpenSkySaveInterface",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface", "OpenSkySessionTesting",
        "OpenSkyTagsTesting",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyCombatAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface", "OpenSkyAudio",
        "OpenSkyBehavior",
        "OpenSkyCamera",
        "OpenSkyCells", "OpenSkyCombat", "OpenSkyCombatInterface", "OpenSkyMenusInterface",
        "OpenSkyFactionsInterface",
        "OpenSkyCrimeInterface", "OpenSkyConditions",
        "OpenSkyDialogueInterface", "OpenSkyEffects",
        "OpenSkyFormatsAnimation", "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyNavigation",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface",
        "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyRendering", "OpenSkyRuntimeState",
        "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkyWorld",
        "OpenSkyWorldConditions", "OpenSkyWorldInterface", "OpenSkyWorldState",
        "OpenSkyQuestsInterface"
    ],
    tests: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface", "OpenSkyAudio",
        "OpenSkyBehavior",
        "OpenSkyCamera", "OpenSkyCombat", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyFactionsInterface", "OpenSkyFeaturesTesting",
        "OpenSkyDialogueInterface", "OpenSkyEngineTesting", "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyFormatsTesting", "OpenSkyGameData",
        "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyPlayer", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkySessionTesting", "OpenSkyWorldInterface",
        "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyInventoryAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyCells", "OpenSkyConditions", "OpenSkyCrimeInterface",
        "OpenSkyFactionsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyGameData", "OpenSkyInventory",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyMenusInterface",
        "OpenSkyPerceptionInterface", "OpenSkyPlayer", "OpenSkyProgressionInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyRuntimeState",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface", "OpenSkyWorldConditions",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyActorsInterface",
        "OpenSkyCombatInterface",
        "OpenSkyDialogueInterface", "OpenSkyQuestsInterface", "OpenSkyWorld"
    ],
    tests: [
        "OpenSkyQuestsInterface",
        "OpenSkyActorsInterface", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface",
        "OpenSkyEngineTesting", "OpenSkyFeaturesTesting", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyFormatsTesting", "OpenSkyGameData", "OpenSkyInventory",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyMenusInterface",
        "OpenSkyProgressionInterface", "OpenSkyRenderCore", "OpenSkyRendering",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface",
        "OpenSkySessionTesting", "OpenSkyWorldInterface", "OpenSkyWorldState",
        "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyMagicAdapters",
    dependencies: [
        "OpenSkyActorPresentation", "OpenSkyActorsInterface", "OpenSkyBehavior", "OpenSkyCells",
        "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyDialogueInterface", "OpenSkyEffects",
        "OpenSkyFactionsInterface", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagic", "OpenSkyMagicInterface",
        "OpenSkyMenusInterface", "OpenSkyNavigation", "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface", "OpenSkyQuestsInterface", "OpenSkyRenderCore",
        "OpenSkyRendering",
        "OpenSkyRuntimeState", "OpenSkyScriptingInterface", "OpenSkySessionInterface",
        "OpenSkyTerrain", "OpenSkyWorld", "OpenSkyWorldConditions", "OpenSkyWorldInterface",
        "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyActorsInterface", "OpenSkyBehavior", "OpenSkyCells", "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyDialogueInterface", "OpenSkyEngineTesting",
        "OpenSkyFactionsInterface", "OpenSkyFeaturesTesting",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsTesting", "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagic",
        "OpenSkyMagicInterface", "OpenSkyPhysics", "OpenSkyProgressionInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkySessionTesting", "OpenSkyWorldInterface",
        "OpenSkyWorldState"
    ]
)

targets += composition(
    "OpenSkyMenuAdapters",
    dependencies: [
        "OpenSkyActorsInterface", "OpenSkyAgentControl", "OpenSkyAudio",
        "OpenSkyCamera", "OpenSkyCells", "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyCrimeInterface", "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyLaunch",
        "OpenSkyLoading", "OpenSkyMagicInterface", "OpenSkyMenus", "OpenSkyMenusInterface",
        "OpenSkyNavigation", "OpenSkyPhysics",
        "OpenSkyPlayer", "OpenSkyProgressionInterface", "OpenSkyQuestsInterface",
        "OpenSkyRenderCore",
        "OpenSkyRenderResources",
        "OpenSkyRendering", "OpenSkyRuntimeState", "OpenSkySaveInterface",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface", "OpenSkyTerrain", "OpenSkyWorld",
        "OpenSkyWorldConditions",
        "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyActorsInterface",
        "OpenSkyAgentControl", "OpenSkyAudio", "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrimeInterface", "OpenSkyFactionsInterface",
        "OpenSkyEngineTesting", "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsTesting",
        "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyLaunch", "OpenSkyLoading", "OpenSkyMagicInterface",
        "OpenSkyMenus",
        "OpenSkyMenusInterface", "OpenSkyPlayer", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface", "OpenSkyRenderCore",
        "OpenSkyRendering", "OpenSkySaveInterface", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface",
        "OpenSkySessionTesting",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyProgressionAdapters",
    dependencies: [
        "OpenSkyAudio", "OpenSkyCells", "OpenSkyConditions", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface",
        "OpenSkyPlayer", "OpenSkyProgression", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface",
        "OpenSkyRuntimeState", "OpenSkySessionInterface", "OpenSkyWorldConditions",
        "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyCells", "OpenSkyConditions", "OpenSkyFormatsESM", "OpenSkyGameData",
        "OpenSkyProgression", "OpenSkyProgressionInterface", "OpenSkySessionInterface",
        "OpenSkySessionTesting", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ]
)

targets += composition(
    "OpenSkyScriptAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyAudio", "OpenSkyAgentControl",
        "OpenSkyCells",
        "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyEffects", "OpenSkyFormatsAnimation",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh", "OpenSkyGameData",
        "OpenSkyInventoryInterface", "OpenSkyMagicInterface", "OpenSkyMenusInterface",
        "OpenSkyNavigation", "OpenSkyObjectAnimation", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyQuestsInterface", "OpenSkyRenderCore", "OpenSkyRenderResources", "OpenSkyRendering",
        "OpenSkyRuntimeState", "OpenSkyScripting", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkyWeather", "OpenSkyWorld", "OpenSkyWorldInterface",
        "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyCombatInterface",
        "OpenSkyConditions", "OpenSkyEngineTesting", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsTesting", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyFeaturesTesting", "OpenSkyPhysics", "OpenSkyRendering",
        "OpenSkyRenderCore", "OpenSkyRuntimeState", "OpenSkyScripting", "OpenSkyActorsInterface",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface", "OpenSkySessionTesting",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkySessionAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface",
        "OpenSkyAgentControl",
        "OpenSkyAudio", "OpenSkyCells",
        "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyCrimeInterface",
        "OpenSkyDialogueInterface",
        "OpenSkyEffects", "OpenSkyFormatsCore", "OpenSkyFormatsESM",
        "OpenSkyFormatsESS", "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyLoading",
        "OpenSkyMagicInterface",
        "OpenSkyMenusInterface", "OpenSkyPhysics",
        "OpenSkyPlayer", "OpenSkyQuestsInterface", "OpenSkyRenderCore",
        "OpenSkyRenderResources", "OpenSkyRendering", "OpenSkyRuntimeState", "OpenSkySave",
        "OpenSkySaveInterface", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkyWeather", "OpenSkyWorld", "OpenSkyWorldConditions",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldConditionFunctions",
        "OpenSkyFactionsInterface",
        "OpenSkyPerceptionInterface", "OpenSkyProgressionInterface"
    ],
    tests: [
        "OpenSkyEngineTesting",
        "OpenSkyCombatInterface",
        "OpenSkyActorsInterface", "OpenSkyAudio", "OpenSkyBehavior", "OpenSkyConditions",
        "OpenSkyCrimeInterface",
        "OpenSkyDialogueInterface", "OpenSkyFactionsInterface", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM",
        "OpenSkyFormatsTesting",
        "OpenSkyGameData", "OpenSkyInventoryInterface", "OpenSkyMagicInterface",
        "OpenSkyMenusInterface", "OpenSkyFeaturesTesting", "OpenSkyProgressionInterface",
        "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering",
        "OpenSkySaveInterface",
        "OpenSkyScriptingInterface", "OpenSkySessionInterface", "OpenSkySessionTesting",
        "OpenSkyWorldConditionFunctions",
        "OpenSkyWorldInterface", "OpenSkyWorldState", "OpenSkyWorldTesting"
    ]
)

targets += composition(
    "OpenSkyStoryAdapters",
    dependencies: [
        "OpenSkyAIPackages", "OpenSkyActorPresentation", "OpenSkyActorsInterface", "OpenSkyAudio",
        "OpenSkyCells", "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyCrime",
        "OpenSkyCrimeInterface", "OpenSkyDialogue", "OpenSkyDialogueInterface",
        "OpenSkyFactionsInterface",
        "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyMenusInterface", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyPlayer",
        "OpenSkyProgressionInterface", "OpenSkyQuests", "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyRuntimeState", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface", "OpenSkyWorld", "OpenSkyWorldConditions",
        "OpenSkyWorldInterface", "OpenSkyWorldState"
    ],
    tests: [
        "OpenSkyFeaturesTesting",
        "OpenSkyActorPresentation", "OpenSkyActorsInterface", "OpenSkyAudio",
        "OpenSkyCombatInterface", "OpenSkyConditions",
        "OpenSkyCrime", "OpenSkyCrimeInterface", "OpenSkyDialogue", "OpenSkyDialogueInterface",
        "OpenSkyEngineTesting", "OpenSkyFactionsInterface", "OpenSkyFormatsCore",
        "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsTesting", "OpenSkyGameData", "OpenSkyInventoryInterface",
        "OpenSkyMagicInterface", "OpenSkyMenusInterface", "OpenSkyPerceptionInterface",
        "OpenSkyPhysics", "OpenSkyPlayer", "OpenSkyQuests", "OpenSkyQuestsInterface",
        "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyScriptingInterface",
        "OpenSkySessionInterface",
        "OpenSkySessionTesting", "OpenSkyWorldInterface", "OpenSkyWorldState",
        "OpenSkyWorldTesting"
    ]
)

// One run of the game: the session over a loaded world, the menus, and the world load. The
// Mac app and the iPhone app both start the game through it.
targets += composition(
    "OpenSkyPlay",
    dependencies: [
        "OpenSkyActorAdapters", "OpenSkyActorPresentation", "OpenSkyActors",
        "OpenSkyActorsInterface", "OpenSkyAgentAdapters", "OpenSkyAgentControl",
        "OpenSkyAIAdapters", "OpenSkyAIPackages", "OpenSkyAssetCache", "OpenSkyAudio",
        "OpenSkyCamera", "OpenSkyCells", "OpenSkyCombat", "OpenSkyCombatAdapters",
        "OpenSkyCombatInterface", "OpenSkyConditions", "OpenSkyCrime", "OpenSkyCrimeInterface",
        "OpenSkyDialogue", "OpenSkyDialogueInterface", "OpenSkyEffects", "OpenSkyFactions",
        "OpenSkyFactionsInterface", "OpenSkyFormatsCore", "OpenSkyFormatsESM", "OpenSkyFormatsMesh",
        "OpenSkyFormatsSWF", "OpenSkyGameData", "OpenSkyInventory", "OpenSkyInventoryAdapters",
        "OpenSkyInventoryInterface", "OpenSkyLaunch", "OpenSkyLoading", "OpenSkyMagic",
        "OpenSkyMagicAdapters", "OpenSkyMagicInterface", "OpenSkyMenuAdapters", "OpenSkyMenus",
        "OpenSkyMenusInterface", "OpenSkyObjectAnimation", "OpenSkyPerception",
        "OpenSkyPerceptionInterface", "OpenSkyPhysics", "OpenSkyPlayer", "OpenSkyProgression",
        "OpenSkyProgressionAdapters", "OpenSkyProgressionInterface", "OpenSkyQuests",
        "OpenSkyQuestsInterface", "OpenSkyRenderCore", "OpenSkyRendering", "OpenSkyRenderResources",
        "OpenSkyRuntimeState", "OpenSkyScriptAdapters", "OpenSkyScripting",
        "OpenSkyScriptingInterface", "OpenSkySession", "OpenSkySessionAdapters",
        "OpenSkySessionInterface", "OpenSkyShaders", "OpenSkyStoryAdapters", "OpenSkyTerrain",
        "OpenSkyWeather", "OpenSkyWorld", "OpenSkyWorldInterface", "OpenSkyWorldState"
    ]
)

// The openskycli command line (docs/opensky/tools/modules.md): nonisolated, linked by the CLI only.
targets.append(.target(
    name: "OpenSkyCLIArguments", dependencies: checked("OpenSkyCLIArguments", ["ArgumentParser"]),
    swiftSettings: languageSettings
))
deferTests("OpenSkyCLIArgumentsTests", dependencies: ["OpenSkyCLIArguments"])

targets += deferredTests

/// Modules that start other programs, which an iOS app cannot do.
let macOnlyModules: Set = [
    "OpenSkyReference", "OpenSkyPreview"
]

let package = Package(
    name: "OpenSky",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(
            name: "OpenSkyModules",
            targets: ["OpenSkyShaderTypes", "CASTCEncoder"] + libraryTargets
        ),
        // What the iPhone app links today. The simulator SDK has no Metal 4, so an app that
        // links the renderer builds for a device only.
        .library(
            name: "OpenSkyPhoneModules",
            targets: ["OpenSkyShaderTypes"] + libraryTargets.filter { !macOnlyModules.contains($0) }
        ),
        .library(name: "OpenSkyTestSupport", targets: testingTargets + fixtureTargets),
        .library(name: "OpenSkyCLIArguments", targets: ["OpenSkyCLIArguments"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.6.0")
    ],
    targets: targets,
    swiftLanguageModes: [.v6]
)
