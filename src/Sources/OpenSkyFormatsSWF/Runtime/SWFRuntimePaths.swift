// Path resolution and dynamic members for the runtime display tree: dotted or
// slash paths, special targets, and member reads that miss the prototype chain
// (`clip.child`, `clip._x`). Field text is an explicit assignment or the
// field's `VariableName` binding.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// Resolves a dotted or slash-separated path. A leading `/` or a leading
    /// `_root` / `_level0` component makes it absolute; `..` and `_parent` walk
    /// up. Returns nil when any component names nothing.
    public func node(atPath path: String, from origin: SWFDisplayObject) -> SWFDisplayObject? {
        let trimmed = path.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return nil
        }
        var current = trimmed.hasPrefix("/") ? origin.rootObject : origin
        let components = SWFMovieRuntime.pathComponents(trimmed)
        guard !components.isEmpty else {
            return current
        }
        for component in components {
            guard let next = step(from: current, component: component) else {
                return nil
            }
            current = next
        }
        return current
    }

    /// Splits a path into components. Slash segments come first, because `..`
    /// only ever appears in the slash spelling and must not be split on its own
    /// dots; each remaining segment then splits on `.` for the dotted spelling.
    public static func pathComponents(_ path: String) -> [String] {
        path.split(separator: "/").flatMap { segment -> [String] in
            if segment == ".." || segment == "." {
                return [String(segment)]
            }
            return segment.split(separator: ".").map(String.init)
        }
    }

    private func step(from node: SWFDisplayObject, component: String) -> SWFDisplayObject? {
        switch component {
        case "", "this":
            node
        case "_root", "_level0":
            node.rootObject
        case "..", "_parent":
            node.parent
        default:
            node.child(named: component)
        }
    }

    // MARK: - Members

    /// A member of a display object the property table does not hold.
    public func member(_ name: String, of node: SWFDisplayObject) -> AS2Value? {
        TextMembers(owner: self).member(name, of: node)
    }

    /// CLIK members a movie reads before it sets them, where Flash also answers `undefined`.
    /// `focusIndicator` and `textField` are children a component may lack; `width` and
    /// `height` are tested against null before `_width`; the rest are tested, then set.
    public static let unsetComponentMembers: Set = [
        "focusIndicator", "_listeners", "invalidationIntervalID", "inspectableGroupName",
        "buttonRepeatInterval", "textField", "width", "height", "_password", "_selectable"
    ]

    /// A clip's built-in methods stay reachable even when `registerClass`
    /// replaced its `__proto__` with a class that does not `extend MovieClip`.
    /// Flash resolves those natively rather than through the prototype chain,
    /// so this is the equivalent fallback: the prototype chain is consulted
    /// first (a class may legitimately override `gotoAndStop`), and only a
    /// complete miss lands here.
    private func builtinMethod(_ name: String, of node: SWFDisplayObject) -> AS2Value? {
        let prototype = node.isClip ? movieClipPrototype : textFieldPrototype
        guard let found = prototype.lookup(name)?.property.value.functionValue else {
            return nil
        }
        return .object(found)
    }

    /// A member write on a display object. Returning false lets the write fall
    /// through to the ordinary property table, which is what makes CLIK's
    /// `__width` / `__height` pair — ordinary properties, not display
    /// properties — behave.
    public func setMember(_ name: String, of node: SWFDisplayObject, to value: AS2Value) -> Bool {
        TextMembers(owner: self).setMember(name, of: node, to: value)
    }

    // MARK: - Text

    private func textMember(of node: SWFDisplayObject, html: Bool) -> AS2Value? {
        TextMembers(owner: self).textMember(of: node, html: html)
    }

    /// Assigns a field's runtime content and writes the bound variable back, so
    /// a movie that reads `_root.someVar` after setting `field.text` sees the
    /// same string.
    public func setText(_ value: String, of node: SWFDisplayObject) {
        node.textOverride = value
        node.textFormat = node.newTextFormat
        node.textImages = []
        node.textStyles = .none
        node.textHTML = nil
        if
            let characterId = node.characterId,
            let field = editText(characterId), !field.variableName.isEmpty
        {
            writeVariable(field.variableName, from: node, to: .string(value))
        }
        markDirty()
    }

    /// Assigns `htmlText`: the tags drop out, and each `<img>` keeps its place in the line.
    /// A size the tag leaves out comes from the bitmap the movie exports under that name.
    public func setHTMLText(_ html: String, of node: SWFDisplayObject) {
        TextMembers(owner: self).setHTMLText(html, of: node)
    }

    private func authoredHTML(of node: SWFDisplayObject) -> String? {
        TextMembers(owner: self).authoredHTML(of: node)
    }

    /// The pictures a field draws in its lines: those of the last `htmlText`, else those of
    /// its authored HTML.
    func textImages(of node: SWFDisplayObject) -> [SWFInlineImage] {
        TextMembers(owner: self).textImages(of: node)
    }

    /// The styles a field draws in, from the same source as `textImages(of:)`.
    func textStyles(of node: SWFDisplayObject) -> SWFTextStyles {
        TextMembers(owner: self).textStyles(of: node)
    }

    /// The string a field currently draws: an explicit assignment first, then
    /// its `VariableName` binding, then the character's `InitialText`.
    public func text(of node: SWFDisplayObject) -> String? {
        rawText(of: node).map { textTranslator?($0) ?? $0 }
    }

    private func rawText(of node: SWFDisplayObject) -> String? {
        TextMembers(owner: self).rawText(of: node)
    }

    // MARK: - Variable bindings

    /// Splits `a.b.name` into the container path and the trailing property.
    private func binding(
        _ name: String,
        from node: SWFDisplayObject
    ) -> (container: AS2Object, property: String)? {
        var components = SWFMovieRuntime.pathComponents(name)
        guard let property = components.popLast(), !property.isEmpty else {
            return nil
        }
        guard !components.isEmpty else {
            return ((node.parent ?? node.rootObject).object, property)
        }
        let path = (name.hasPrefix("/") ? "/" : "") + components.joined(separator: ".")
        guard let container = self.node(atPath: path, from: node.parent ?? node.rootObject) else {
            return nil
        }
        return (container.object, property)
    }

    private func readVariable(_ name: String, from node: SWFDisplayObject) -> AS2Value? {
        guard let binding = binding(name, from: node) else {
            return nil
        }
        return binding.container.lookup(binding.property)?.property.value
    }

    private func writeVariable(_ name: String, from node: SWFDisplayObject, to value: AS2Value) {
        guard let binding = binding(name, from: node) else {
            return
        }
        binding.container.assign(value, for: binding.property)
    }
}

extension SWFMovieRuntime {
    /// Reads and writes clip members and text field text.
    nonisolated struct TextMembers {
        let owner: SWFMovieRuntime

        func member(_ name: String, of node: SWFDisplayObject) -> AS2Value? {
            if let property = AS2DisplayProperty.named(name) {
                return owner.displayProperty(property, of: node)
            }
            switch name {
            case "_root", "_level0":
                return .object(node.rootObject.object)
            case "_parent":
                return node.parent.map { .object($0.object) }
            case "text", "htmlText":
                return owner.textMember(of: node, html: name == "htmlText")
            case "filters":
                return SWFScriptEffects(runtime: owner.runtime).array(node.effects.filters)
            case "blendMode" where !node.isTextField:
                return .string(SWFScriptEffects.blendName(node.effects.blendMode))
            case "scroll", "maxscroll", "bottomScroll", "numLines", "length", "textWidth",
                 "textHeight":
                return owner.scrollMember(name, of: node)
            case _ where SWFMovieRuntime.textSizingMembers.contains(name) && node.isTextField:
                return owner.textSizing(of: node)?.member(name)
            case "selectable" where node.isTextField, "border" where node.isTextField,
                 "textColor" where node.isTextField:
                return fieldLook(name, of: node)
            default:
                break
            }
            if let child = node.child(named: name) {
                return .object(child.object)
            }
            if SWFMovieRuntime.unsetComponentMembers.contains(name) {
                return .undefined
            }
            return owner.builtinMethod(name, of: node)
        }

        private func fieldLook(_ name: String, of node: SWFDisplayObject) -> AS2Value? {
            if name == "textColor" {
                return owner.textField(of: node).map { .number(Double($0.color?.rgb ?? 0)) }
            }
            guard case let .editText(id) = node.content, let field = owner.editText(id)
            else { return nil }
            return .boolean(name == "border" ? field.flags.border : !field.flags.noSelect)
        }

        func setMember(_ name: String, of node: SWFDisplayObject, to value: AS2Value) -> Bool {
            let runtime = owner.runtime
            if let property = AS2DisplayProperty.named(name) {
                return owner.setDisplayProperty(property, of: node, to: value)
            }
            switch name {
            case "text", "htmlText":
                guard case .editText = node.content else {
                    return false
                }
                let text = runtime.coercion.toString(value)
                if name == "htmlText" {
                    owner.setHTMLText(text, of: node)
                } else {
                    owner.setText(text, of: node)
                }
                return true
            case "textColor" where node.isTextField:
                let number = runtime.coercion.toNumber(value)
                owner.setTextColor(number.isFinite ? Int(number) : 0, of: node)
                return true
            case "filters":
                node.effects.filters = SWFScriptEffects(runtime: runtime).filters(value)
                owner.markDirty()
                return true
            case "blendMode" where !node.isTextField:
                node.effects.blendMode = SWFScriptEffects(runtime: runtime).blendMode(value)
                owner.markDirty()
                return true
            case "scroll":
                return owner.setTextScroll(value, of: node)
            default:
                return owner.setTextSizing(name, of: node, to: value)
            }
        }

        func textMember(of node: SWFDisplayObject, html: Bool) -> AS2Value? {
            guard case .editText = node.content else {
                return nil
            }
            let plain = owner.text(of: node) ?? ""
            if html, let source = node.textHTML ?? owner.authoredHTML(of: node) {
                return .string(source)
            }
            guard html, !node.textImages.isEmpty else { return .string(plain) }
            return .string(SWFHTMLText.restoringImages(in: plain, images: node.textImages))
        }

        func setHTMLText(_ html: String, of node: SWFDisplayObject) {
            let parsed = SWFHTMLText.parseStyled(html)
            node.newTextFormat = nil
            owner.setText(parsed.text, of: node)
            node.textStyles = parsed.styles
            node.textHTML = html
            node.textImages = parsed.images.map { image in
                var sized = image
                if
                    let id = owner.movie.exportedNames[image.source],
                    let bitmap = owner.movie.bitmap(id)
                {
                    sized.width = sized.width > 0 ? sized.width : Float(bitmap.width)
                    sized.height = sized.height > 0 ? sized.height : Float(bitmap.height)
                    sized.bitmapHeight = Float(bitmap.height)
                }
                return sized
            }
        }

        func authoredHTML(of node: SWFDisplayObject) -> String? {
            guard
                node.textOverride == nil, let field = node.characterId.flatMap(owner.editText),
                field.flags.html else { return nil }
            return field.initialText
        }

        func textImages(of node: SWFDisplayObject) -> [SWFInlineImage] {
            guard node.textOverride == nil else { return node.textImages }
            return node.characterId.flatMap(owner.editText)?.htmlContent?.images ?? []
        }

        func textStyles(of node: SWFDisplayObject) -> SWFTextStyles {
            var styles = node.textStyles
            if node.textOverride == nil {
                styles = node.characterId.flatMap(owner.editText)?.htmlContent?.styles ?? .none
            }
            if node.textFormat?.coversStyles == true {
                for index in styles.spans.indices {
                    (styles.spans[index].color, styles.spans[index].alpha) = (nil, nil)
                }
            }
            return styles
        }

        func rawText(of node: SWFDisplayObject) -> String? {
            let runtime = owner.runtime
            if let override = node.textOverride {
                return override
            }
            guard let characterId = node.characterId, let field = owner.editText(characterId) else {
                return nil
            }
            if
                !field.variableName.isEmpty, let bound = owner.readVariable(
                    field.variableName,
                    from: node
                ),
                bound != .undefined
            {
                return runtime.coercion.toString(bound)
            }
            return field.plainText
        }
    }
}
