// Bold and italic, and the game's choice among the forms of one font: the exact style
// first, else the plain form with its shape changed.
// See docs/skyrim/formats/swf-text.md#html-text.

import Foundation

nonisolated public struct SWFFontStyle: Hashable, Sendable {
    public var isBold = false
    public var isItalic = false

    public static let plain = SWFFontStyle()
    /// A made italic moves a point sideways by this part of its height, a slant of 0.28 radians.
    public static let madeSlant: Float = 0.2875
    /// A made bold adds this part of the font size on each side of the outline.
    public static let madeWidening: Float = 0.0275

    public init(isBold: Bool = false, isItalic: Bool = false) {
        self.isBold = isBold
        self.isItalic = isItalic
    }

    func union(_ other: SWFFontStyle) -> SWFFontStyle {
        SWFFontStyle(isBold: isBold || other.isBold, isItalic: isItalic || other.isItalic)
    }

    func subtracting(_ other: SWFFontStyle) -> SWFFontStyle {
        SWFFontStyle(isBold: isBold && !other.isBold, isItalic: isItalic && !other.isItalic)
    }
}

nonisolated extension SWFFontDefinition {
    var style: SWFFontStyle {
        SWFFontStyle(isBold: flags.bold, isItalic: flags.italic)
    }
}

/// A font to draw with, and the part of the asked style its own glyphs do not have.
nonisolated public struct SWFStyledFont: Equatable, Sendable {
    public let font: SWFFontDefinition
    public var made: SWFFontStyle

    public init(font: SWFFontDefinition, made: SWFFontStyle = .plain) {
        self.font = font
        self.made = made
    }

    /// The atlas key part that tells two forms of one font name apart.
    public var form: Form {
        Form(name: font.name, style: font.style, made: made)
    }

    public struct Form: Hashable, Sendable {
        let name: String
        let style: SWFFontStyle
        let made: SWFFontStyle
    }

    /// Picks `style` among the forms of one font. Nil without a form.
    static func pick(_ style: SWFFontStyle, from forms: [SWFFontDefinition]) -> SWFStyledFont? {
        if let exact = forms.first(where: { $0.style == style }) {
            return SWFStyledFont(font: exact)
        }
        guard let base = forms.first(where: { $0.style == .plain }) ?? forms.first else {
            return nil
        }
        return SWFStyledFont(font: base, made: style.subtracting(base.style))
    }
}
