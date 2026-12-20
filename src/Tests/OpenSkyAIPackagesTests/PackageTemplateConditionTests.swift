// A package of kind 18 or 19 that uses a template also needs the template's conditions to
// pass (docs/skyrim/formats/packages.md). Synthetic records only.

import Foundation
@testable import OpenSkyAIPackages
@testable import OpenSkyConditions
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageTemplateConditionTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)

    /// `GetIsID(0x999) == 1`, which no subject in these tests meets.
    private static func failingCondition() -> ESMField {
        let field = DialogueFixture.condition(
            functionIndex: 72, comparisonValue: 1, parameter1: 0x999
        )
        return ESMField(type: "CTDA", data: Data(field.dropFirst(6)))
    }

    private func picked(kind: Package.Kind) throws -> FormID? {
        let template = try PackageRuntimeFixture.package(
            id: 0x200, editorID: "Template", condition: Self.failingCondition(), kind: .template
        )
        let packages = try [
            template,
            PackageRuntimeFixture.package(id: 0x101, editorID: "Uses", template: 0x200, kind: kind),
            PackageRuntimeFixture.package(id: 0x102, editorID: "Fallback")
        ]
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x101, 0x102])
        let store = PackageStore(
            packages: packages,
            actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:]),
            formLists: [:]
        )
        var runtime = ActorPackageRuntime(store: store, conditionFunctions: .standard)
        try runtime.register(actor: Self.actor, base: base.formID)
        runtime.advance(clock: GameClock(hour: 9)) { _ in ConditionContext() }
        return runtime.currentPackage(for: Self.actor)?.package.formID
    }

    @Test func aFailedTemplateConditionSkipsThePackage() throws {
        #expect(try picked(kind: .package) == FormID(0x102))
        #expect(try picked(kind: .template) == FormID(0x102))
    }

    @Test func anOlderKindIgnoresItsTemplateConditions() throws {
        #expect(try picked(kind: .unknown(5)) == FormID(0x101))
    }
}
