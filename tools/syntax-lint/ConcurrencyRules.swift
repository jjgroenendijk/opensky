// The concurrency rules (docs/opensky/decisions/concurrency.md, "Rules for new code").

import SwiftSyntax

/// Each file creates a queue that has its row in docs/opensky/decisions/concurrency.md.
let queueOwners =
    "src/Sources/(OpenSkyGameData/AssetLoader|OpenSkyAudio/WorldAudioEngine|OpenSkyCells/CellBuildRunner"
    + "|OpenSkyDiagnostics/FrameProfileWriter|OpenSkyCells/CellWarmupReader"
    + "|OpenSkyScriptAdapters/ScriptLogDisk)\\.swift$"

let concurrencyRules: [Rule] = [
    Rule(
        id: "unchecked_sendable",
        message: "Keep shared state in a Mutex or make the type a Sendable value (docs/opensky/decisions/concurrency.md)",
        included: "src/Sources/.*\\.swift$"
    ) { tree in
        Finder<AttributedTypeSyntax>.run(tree) { type in
            hasAttribute(type.attributes, "unchecked") && type.baseType.trimmedDescription == "Sendable"
        }
    },
    Rule(
        id: "detached_task",
        message: "Load through a serial worker or a @concurrent function (docs/opensky/decisions/concurrency.md)",
        included: "src/Sources/.*\\.swift$"
    ) { tree in
        Finder<MemberAccessExprSyntax>.run(tree) { isMember($0, base: "Task", name: "detached") }
    },
    Rule(
        id: "main_queue_or_semaphore",
        message: "The main actor never waits for a worker; drain a Mutex mailbox instead (docs/opensky/decisions/concurrency.md)",
        included: "src/Sources/.*\\.swift$"
    ) { tree in
        union(
            Finder<MemberAccessExprSyntax>.run(tree) { isMember($0, base: "DispatchQueue", name: "main") },
            Finder<TokenSyntax>.run(tree) { $0.tokenKind == .identifier("DispatchSemaphore") }
        )
    },
    Rule(
        id: "new_dispatch_queue",
        message: "Use an existing worker; a new queue needs a row in docs/opensky/decisions/concurrency.md and its file in this rule",
        included: "src/Sources/.*\\.swift$",
        excluded: queueOwners
    ) { tree in
        union(
            Finder<FunctionCallExprSyntax>.run(tree) { call in
                call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text == "DispatchQueue"
            },
            Finder<MemberAccessExprSyntax>.run(tree) { isMember($0, base: "DispatchQueue", name: "global") }
        )
    }
]
