// The measured AS2 contract of `Interface\creditsmenu.swf`. The movie makes
// `_root.CodeObj` itself; the engine fills it with `requestCredits(field)`,
// `getScrollSpeed()`, and `closeMenu()`, then calls `onCodeObjectInit`.
// See docs/skyrim/ui/main-menu.md#credits.

import Foundation
import OpenSkyFormatsSWF

nonisolated enum CreditsMenuMovieBridge: Sendable {
    static let moviePath = "interface\\creditsmenu.swf"
    /// The credits text in the interface archive.
    static let creditsPath = "interface\\credits.txt"
    static let codeObjectName = "CodeObj"
    /// Fills `CodeObj` and starts the scroll. `onClose` runs when the text has
    /// scrolled past or the player leaves.
    static func activate(
        runtime: SWFMovieRuntime,
        credits: String,
        scrollSpeed: Double = Double(TitleMenuSettings.vanilla.creditsScrollSpeed),
        onClose: @escaping @MainActor @Sendable () -> Void
    ) {
        runtime.registerHostFunction("PlaySound") { _ in .undefined }
        let codeObject: AS2Object
        if let existing = runtime.root.object.lookup(codeObjectName)?.property.value.objectValue {
            codeObject = existing
        } else {
            codeObject = runtime.runtime.makeObject()
            runtime.root.object.define(.object(codeObject), for: codeObjectName)
        }
        let text = SWFEditText.stripHTML(credits)
        let request: (AS2CallContext) throws -> AS2Value = { [weak runtime] context in
            if let field = SWFDisplayObject.resolve(context.arguments.first?.objectValue) {
                runtime?.setText(text, of: field)
            }
            return .undefined
        }
        AS2Runtime.method(runtime.runtime, on: codeObject, name: "requestCredits", body: request)
        AS2Runtime.method(runtime.runtime, on: codeObject, name: "getScrollSpeed") { _ in
            .number(scrollSpeed)
        }
        AS2Runtime.method(runtime.runtime, on: codeObject, name: "closeMenu") { _ in
            MainActor.assumeIsolated { onClose() }
            return .undefined
        }
        runtime.callMovie(
            "SetPlatform", arguments: [.number(SystemMenuMovieBridge.pcPlatform), .boolean(false)]
        )
        runtime.callMovie("onCodeObjectInit")
    }
}
