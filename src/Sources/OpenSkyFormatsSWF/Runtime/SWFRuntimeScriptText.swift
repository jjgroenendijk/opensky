// Text fields a script makes with `MovieClip.createTextField`. The movie holds no
// DefineEditText for them, so the runtime keeps their definitions, under character ids
// counted down from the top of the `UI16` range. See docs/skyrim/ui/as2-display-runtime.md#text.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// A DefineEditText from the movie, or one a script made.
    public func editText(_ id: UInt16) -> SWFEditText? {
        movie.editText(id) ?? scriptEditTexts[id]
    }

    /// A text node's field with the node's own box, format, and sizing, which one field
    /// has apart from the character every instance shares. A field that sizes itself has
    /// its grown box.
    public func textField(of node: SWFDisplayObject) -> SWFEditText? {
        guard case let .editText(id) = node.content, let field = editText(id) else { return nil }
        var own = node.textBounds.map(field.withBounds) ?? field
        if let format = text(of: node)?.isEmpty == false ? node.textFormat : node.newTextFormat {
            own = own.withFormat(format)
        }
        guard node.textSizing != nil || field.flags.autoSize else { return own }
        let sizing = node.textSizing ?? SWFTextSizing(flags: field.flags)
        own.flags.wordWrap = sizing.wordWrap
        own.flags.multiline = sizing.multiline
        own.placing = sizing.placing
        if sizing.grows {
            TextBoxGrowth(owner: self).grow(&own, sizing: sizing, node: node)
        }
        return own
    }

    /// `createTextField(name, depth, x, y, width, height)`, with `frame` in parent twips. The
    /// field asks for the default font, which draws only through a font library, as in the
    /// game; a script's `setNewTextFormat` names another.
    func createTextField(
        named name: String,
        in parent: SWFDisplayObject,
        depth: UInt16,
        frame: SWFRect
    ) -> SWFDisplayObject {
        TextFieldCreation(owner: self).createTextField(
            named: name,
            in: parent,
            depth: depth,
            frame: frame
        )
    }

    private func nextScriptCharacterID() -> UInt16 {
        var id = UInt16.max - UInt16(min(scriptEditTexts.count, Int(UInt16.max)))
        while movie.characters[id] != nil || scriptEditTexts[id] != nil, id > 0 {
            id -= 1
        }
        return id
    }
}

extension SWFMovieRuntime {
    /// Creates a text field from a script.
    nonisolated struct TextFieldCreation {
        let owner: SWFMovieRuntime

        func createTextField(
            named name: String,
            in parent: SWFDisplayObject,
            depth: UInt16,
            frame: SWFRect
        ) -> SWFDisplayObject {
            let textFieldPrototype = owner.textFieldPrototype
            let characterId = owner.nextScriptCharacterID()
            // A script's field is dynamic: the player cannot type in it.
            var flags = SWFEditTextFlags()
            flags.readOnly = true
            owner.scriptEditTexts[characterId] = SWFEditText(
                characterId: characterId,
                bounds: SWFRect(
                    xMin: 0, xMax: frame.xMax - frame.xMin,
                    yMin: 0, yMax: frame.yMax - frame.yMin
                ),
                flags: flags, fontID: nil, fontClass: SWFMovieRuntime.defaultTextFont,
                fontHeight: 240,
                color: nil, maxLength: nil, layout: nil, variableName: "", initialText: nil,
                htmlParse: SWFHTMLParse()
            )
            let created = SWFDisplayObject(content: .editText(characterId))
            created.object.prototype = textFieldPrototype
            created.object.typeOverride = nil
            created.name = name
            created.moveTo(twipsX: frame.xMin, twipsY: frame.yMin)
            parent.addChild(created, atDepth: depth)
            owner.markDirty()
            return created
        }
    }
}
