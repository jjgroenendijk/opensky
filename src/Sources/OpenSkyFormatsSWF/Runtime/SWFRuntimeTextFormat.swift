// `TextFormat`, and a field's `textColor` and text format functions. A field draws in one
// font, size, and colour, so a format applies to the whole field. A font name that no font
// library maps draws nothing (docs/skyrim/formats/swf-text.md#finding-a-font-in-the-game).
// Which text a format reaches:
// docs/skyrim/ui/as2-display-runtime.md#text-colour-and-text-format.

import Foundation

/// The parts of a script's `TextFormat` a field draws with; nil keeps the field's own.
nonisolated public struct SWFTextFormat: Equatable, Sendable {
    public var font: String?
    /// Points, which are stage pixels.
    public var size: Double?
    /// Only its red, green, and blue count.
    public var color: SWFColor?
    public var alpha: UInt8?
    /// Whether the colour goes over the colours of an HTML text too, as `textColor` does.
    var coversStyles = false

    public init(
        font: String? = nil, size: Double? = nil, color: SWFColor? = nil, alpha: UInt8? = nil
    ) {
        self.font = font
        self.size = size
        self.color = color
        self.alpha = alpha
    }

    /// This format with every part `newer` sets laid over it.
    func merged(with newer: SWFTextFormat) -> SWFTextFormat {
        var merged = SWFTextFormat(
            font: newer.font ?? font, size: newer.size ?? size, color: newer.color ?? color,
            alpha: newer.alpha ?? alpha
        )
        merged.coversStyles = coversStyles || newer.coversStyles
        return merged
    }
}

nonisolated extension SWFEditText {
    /// The same field drawn with a script's format.
    public func withFormat(_ format: SWFTextFormat) -> SWFEditText {
        var field = self
        if let font = format.font {
            (field.fontID, field.fontClass) = (nil, font)
        }
        if let size = format.size {
            field.fontHeight = UInt16(clamping: Int((size * 20).rounded()))
        }
        if format.color != nil || format.alpha != nil {
            let own = color ?? SWFColor(rgb: 0)
            field.color = (format.color ?? own).withAlpha(format.alpha ?? own.alpha)
        }
        return field
    }
}

nonisolated extension SWFMovieRuntime {
    /// A field with no font names this one, at 12 points in black.
    static let defaultTextFont = "Times New Roman"

    static func installTextFormat(_ runtime: AS2Runtime, fieldPrototype: AS2Object) {
        let prototype = AS2Object(prototype: runtime.objectPrototype)
        AS2Runtime.constructor(runtime, name: "TextFormat", prototype: prototype) { context in
            guard let instance = context.thisObject else { return .undefined }
            instance.define(context.argument(0), for: "font")
            instance.define(context.argument(1), for: "size")
            try SWFTextFormatColor(of: instance, in: context.runtime)
                .setRGB(context.argument(2), context)
            return .undefined
        }
        for (name, isNew) in [("setTextFormat", false), ("setNewTextFormat", true)] {
            AS2Runtime.method(runtime, on: fieldPrototype, name: name) { context in
                try TextFormatNatives.applyTextFormat(context, isNew: isNew)
            }
        }
        for (name, isNew) in [("getTextFormat", false), ("getNewTextFormat", true)] {
            AS2Runtime.method(runtime, on: fieldPrototype, name: name) { context in
                TextFormatNatives.textFormatObject(context, isNew: isNew)
            }
        }
    }

    /// The field as later text draws in it.
    func newTextField(of node: SWFDisplayObject) -> SWFEditText? {
        guard case let .editText(id) = node.content, let field = editText(id) else { return nil }
        return node.newTextFormat.map(field.withFormat) ?? field
    }

    /// `textColor`: the text that is there turns opaque, and later text keeps its alpha.
    func setTextColor(_ rgb: Int, of node: SWFDisplayObject) {
        let color = SWFColor(rgb: rgb)
        var format = SWFTextFormat(color: color, alpha: 255)
        format.coversStyles = true
        if text(of: node)?.isEmpty == false {
            node.textFormat = (node.textFormat ?? SWFTextFormat()).merged(with: format)
        }
        node.newTextFormat = (node.newTextFormat ?? SWFTextFormat())
            .merged(with: SWFTextFormat(color: color))
        markDirty()
    }
}

nonisolated extension SWFColor {
    /// An opaque colour from a `0xRRGGBB` number.
    init(rgb: Int) {
        self.init(
            red: UInt8(truncatingIfNeeded: rgb >> 16), green: UInt8(truncatingIfNeeded: rgb >> 8),
            blue: UInt8(truncatingIfNeeded: rgb), alpha: 255
        )
    }

    var rgb: Int {
        Int(red) << 16 | Int(green) << 8 | Int(blue)
    }

    func withAlpha(_ alpha: UInt8) -> SWFColor {
        SWFColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension SWFMovieRuntime {
    /// Runs the `TextFormat` methods of a text field.
    nonisolated enum TextFormatNatives {
        /// `setTextFormat(format)` with `isNew` false changes the text that is there, and
        /// `setNewTextFormat(format)` the default for later text. The forms with a character
        /// range are ignored, because a field draws in one format.
        static func applyTextFormat(_ context: AS2CallContext, isNew: Bool) throws -> AS2Value {
            guard
                context.arguments.count == 1,
                let owner = SWFMovieRuntime.movieRuntime(context),
                let node = SWFMovieRuntime.node(context),
                let object = context.argument(0).objectValue,
                isNew || owner.text(of: node)?.isEmpty == false
            else {
                return .undefined
            }
            let format = try parsed(object, in: context)
            let field = isNew ? \SWFDisplayObject.newTextFormat : \.textFormat
            node[keyPath: field] = (node[keyPath: field] ?? SWFTextFormat()).merged(with: format)
            owner.markDirty()
            return .undefined
        }

        private static func parsed(
            _ object: AS2Object, in context: AS2CallContext
        ) throws -> SWFTextFormat {
            let read = { (name: String) -> AS2Value? in
                guard let value = object.lookup(name)?.property.value else { return nil }
                return SWFTextFormatColor.isSet(value) ? value : nil
            }
            var format = SWFTextFormat()
            if let font = read("font") {
                format.font = try context.interpreter.toString(font)
            }
            if let size = read("size") {
                let points = try context.interpreter.toNumber(size)
                format.size = points.isFinite ? max(0, points) : nil
            }
            if let state = SWFTextFormatColor.of(object) {
                format.color = state.rgb.map(SWFColor.init(rgb:))
                format.alpha = state.alpha ?? (state.rgb == nil ? nil : 255)
            } else if let color = read("color") {
                let rgb = try context.interpreter.toNumber(color)
                format.color = rgb.isFinite ? SWFColor(rgb: Int(rgb)) : nil
                format.alpha = format.color?.alpha
            }
            return format
        }

        /// The format of the text, with nothing set when there is none, or of later text.
        static func textFormatObject(_ context: AS2CallContext, isNew: Bool) -> AS2Value {
            let result = context.runtime.makeObject()
            let state = SWFTextFormatColor(of: result, in: context.runtime)
            guard
                let owner = SWFMovieRuntime.movieRuntime(context),
                let node = SWFMovieRuntime.node(context),
                let field = isNew ? owner.newTextField(of: node) : owner.textField(of: node),
                isNew || owner.text(of: node)?.isEmpty == false
            else {
                return .object(result)
            }
            let font = field.fontClass ?? field.fontID.flatMap { id in
                owner.movie.font(id)?.name ?? owner.movie.importedNames[id]
            } ?? SWFMovieRuntime.defaultTextFont
            result.define(.string(font), for: "font")
            result.define(.number(Double(field.fontHeight ?? 240) / 20), for: "size")
            (state.rgb, state.alpha) = (field.color?.rgb ?? 0, field.color?.alpha ?? 255)
            return .object(result)
        }
    }
}
