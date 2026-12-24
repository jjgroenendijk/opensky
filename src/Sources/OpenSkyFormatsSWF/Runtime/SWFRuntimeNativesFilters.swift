// The `flash.filters` classes, and `filters` and `blendMode` of a display object. Names and
// defaults: docs/skyrim/formats/swf-display-list.md#actionscript.

import Foundation

/// A filter class a script can build. Its members are the constructor's parameters, in order.
nonisolated enum SWFScriptFilter: String, CaseIterable {
    case dropShadow = "DropShadowFilter"
    case glow = "GlowFilter"
    case blur = "BlurFilter"
    case bevel = "BevelFilter"
    case colorMatrix = "ColorMatrixFilter"

    /// Marks an instance, so a filter list knows the class.
    final class Mark {
        let kind: SWFScriptFilter

        init(_ kind: SWFScriptFilter) {
            self.kind = kind
        }
    }

    /// Each member and the value it takes when the script gives none.
    var members: [(name: String, preset: AS2Value)] {
        switch self {
        case .dropShadow:
            [
                ("distance", .number(4)), ("angle", .number(45)), ("color", .number(0)),
                ("alpha", .number(1)), ("blurX", .number(4)), ("blurY", .number(4)),
                ("strength", .number(1)), ("quality", .number(1)), ("inner", .boolean(false)),
                ("knockout", .boolean(false)), ("hideObject", .boolean(false))
            ]
        case .glow:
            [
                ("color", .number(0xFF0000)), ("alpha", .number(1)), ("blurX", .number(6)),
                ("blurY", .number(6)), ("strength", .number(2)), ("quality", .number(1)),
                ("inner", .boolean(false)), ("knockout", .boolean(false))
            ]
        case .blur:
            [("blurX", .number(4)), ("blurY", .number(4)), ("quality", .number(1))]
        case .bevel:
            [
                ("distance", .number(4)), ("angle", .number(45)),
                ("highlightColor", .number(0xFFFFFF)), ("highlightAlpha", .number(1)),
                ("shadowColor", .number(0)), ("shadowAlpha", .number(1)),
                ("blurX", .number(4)), ("blurY", .number(4)), ("strength", .number(1)),
                ("quality", .number(1)), ("type", .string("inner")), ("knockout", .boolean(false))
            ]
        case .colorMatrix:
            [("matrix", .undefined)]
        }
    }
}

nonisolated extension SWFMovieRuntime {
    static func installFilters(_ runtime: AS2Runtime) {
        let package = runtime.makeObject()
        for kind in SWFScriptFilter.allCases {
            let prototype = AS2Object(prototype: runtime.objectPrototype)
            let constructor = AS2Runtime.constructor(
                runtime, name: kind.rawValue, prototype: prototype
            ) { context in
                guard let instance = context.thisObject else { return .undefined }
                instance.hostPayload = SWFScriptFilter.Mark(kind)
                for (index, member) in kind.members.enumerated() {
                    let given = context.argument(index)
                    instance.assign(given == .undefined ? member.preset : given, for: member.name)
                }
                return .undefined
            }
            AS2Runtime.method(runtime, on: prototype, name: "clone") { context in
                guard let source = context.thisObject else { return .undefined }
                let copy = AS2Object(prototype: source.prototype)
                copy.hostPayload = SWFScriptFilter.Mark(kind)
                for member in kind.members {
                    copy.assign(
                        source.lookup(member.name)?.property.value ?? member.preset,
                        for: member.name
                    )
                }
                return .object(copy)
            }
            package.define(.object(constructor), for: kind.rawValue, flags: .dontEnumerate)
        }
        let flash = runtime.globalObject.lookup("flash")?.property.value.objectValue
            ?? runtime.makeObject()
        flash.define(.object(package), for: "filters", flags: .dontEnumerate)
        runtime.globalObject.define(.object(flash), for: "flash", flags: .dontEnumerate)
    }
}

/// `filters` and `blendMode` as a script reads and sets them.
nonisolated struct SWFScriptEffects {
    let runtime: AS2Runtime

    static let blendNames = [
        "normal", "layer", "multiply", "screen", "lighten", "darken", "difference", "add",
        "subtract", "invert", "alpha", "erase", "overlay", "hardlight"
    ]

    static func blendName(_ mode: UInt8?) -> String {
        let index = Int(mode ?? 1) - 1
        return blendNames.indices.contains(index) ? blendNames[index] : blendNames[0]
    }

    /// A script gives a name, or a number from 1 to 14.
    func blendMode(_ value: AS2Value) -> UInt8 {
        if case let .string(name) = value {
            return UInt8((Self.blendNames.firstIndex(of: name) ?? 0) + 1)
        }
        return UInt8(exactly: runtime.coercion.toNumber(value)) ?? 1
    }

    /// A new array of new filter objects: a script changes the list only by setting it.
    func array(_ filters: [SWFFilter]) -> AS2Value {
        .object(runtime.makeArray(filters.compactMap(object)))
    }

    func filters(_ value: AS2Value) -> [SWFFilter] {
        guard let list = value.objectValue, let count = list.arrayLength else { return [] }
        return (0 ..< count).compactMap { index in
            list.element(at: index).objectValue.flatMap(filter)
        }
    }

    private func object(_ filter: SWFFilter) -> AS2Value? {
        switch filter {
        case let .shadow(shadow):
            make(shadow.isGlow ? .glow : .dropShadow, [
                "distance": .number(Double(shadow.distance)), "angle": degrees(shadow.angle),
                "color": Self.rgb(shadow.color), "alpha": Self.alpha(shadow.color),
                "blurX": .number(Double(shadow.blurX)), "blurY": .number(Double(shadow.blurY)),
                "strength": .number(Double(shadow.strength)), "quality": .integer(shadow.passes),
                "inner": .boolean(shadow.isInner), "knockout": .boolean(shadow.isKnockout),
                "hideObject": .boolean(!shadow.drawsSource)
            ])
        case let .blur(blur):
            make(.blur, [
                "blurX": .number(Double(blur.x)), "blurY": .number(Double(blur.y)),
                "quality": .integer(blur.passes)
            ])
        case let .bevel(bevel):
            make(.bevel, bevelMembers(bevel))
        case let .colorMatrix(values):
            make(.colorMatrix, [
                "matrix": .object(runtime.makeArray(values.map { .number(Double($0)) }))
            ])
        case .other:
            nil
        }
    }

    private func bevelMembers(_ bevel: SWFBevelFilter) -> [String: AS2Value] {
        let shadow = bevel.shadow
        let side = switch bevel.side {
        case .inner: "inner"
        case .outer: "outer"
        case .full: "full"
        }
        return [
            "distance": .number(Double(shadow.distance)), "angle": degrees(shadow.angle),
            "highlightColor": Self.rgb(bevel.highlight),
            "highlightAlpha": Self.alpha(bevel.highlight),
            "shadowColor": Self.rgb(shadow.color), "shadowAlpha": Self.alpha(shadow.color),
            "blurX": .number(Double(shadow.blurX)), "blurY": .number(Double(shadow.blurY)),
            "strength": .number(Double(shadow.strength)), "quality": .integer(shadow.passes),
            "type": .string(side), "knockout": .boolean(shadow.isKnockout)
        ]
    }

    private func make(_ kind: SWFScriptFilter, _ values: [String: AS2Value]) -> AS2Value {
        let package = runtime.globalObject.lookup("flash")?.property.value.objectValue?
            .lookup("filters")?.property.value.objectValue
        let prototype = package?.lookup(kind.rawValue)?.property.value.objectValue?
            .lookup("prototype")?.property.value.objectValue
        let instance = AS2Object(prototype: prototype ?? runtime.objectPrototype)
        instance.hostPayload = SWFScriptFilter.Mark(kind)
        for member in kind.members {
            instance.assign(values[member.name] ?? member.preset, for: member.name)
        }
        return .object(instance)
    }

    private func filter(_ object: AS2Object) -> SWFFilter? {
        guard let kind = (object.hostPayload as? SWFScriptFilter.Mark)?.kind else { return nil }
        let members = Members(object: object, coercion: runtime.coercion)
        switch kind {
        case .dropShadow, .glow:
            var shadow = members.shadow(color: "color", alpha: "alpha")
            shadow.isGlow = kind == .glow
            shadow.isInner = members.flag("inner")
            shadow.drawsSource = !members.flag("hideObject")
            return .shadow(shadow)
        case .blur:
            return .blur(SWFBlurFilter(
                x: members.number("blurX"), y: members.number("blurY"), passes: members.passes
            ))
        case .bevel:
            var bevel = SWFBevelFilter(
                shadow: members.shadow(color: "shadowColor", alpha: "shadowAlpha"),
                highlight: members.color("highlightColor", alpha: "highlightAlpha")
            )
            switch members.text("type") {
            case "inner": bevel.side = .inner
            case "full": bevel.side = .full
            default: bevel.side = .outer
            }
            return .bevel(bevel)
        case .colorMatrix:
            guard
                let matrix = members.value("matrix").objectValue,
                matrix.arrayLength == SWFFilter.colorMatrixCount
            else { return nil }
            return .colorMatrix((0 ..< SWFFilter.colorMatrixCount).map { index in
                Members.finite(runtime.coercion.toNumber(matrix.element(at: index)))
            })
        }
    }

    private func degrees(_ radians: Float) -> AS2Value {
        .number(Double(radians) * 180 / .pi)
    }

    private static func rgb(_ color: SWFColor) -> AS2Value {
        .integer(Int(color.red) << 16 | Int(color.green) << 8 | Int(color.blue))
    }

    private static func alpha(_ color: SWFColor) -> AS2Value {
        .number(Double(color.alpha) / 255)
    }

    /// The members of one filter object, read as numbers, flags, and colours.
    private struct Members {
        let object: AS2Object
        let coercion: AS2Coercion

        static func finite(_ value: Double) -> Float {
            value.isFinite ? Float(value) : 0
        }

        func value(_ name: String) -> AS2Value {
            object.lookup(name)?.property.value ?? .undefined
        }

        func number(_ name: String) -> Float {
            Self.finite(coercion.toNumber(value(name)))
        }

        func flag(_ name: String) -> Bool {
            coercion.toBoolean(value(name))
        }

        func text(_ name: String) -> String {
            coercion.toString(value(name))
        }

        var passes: Int {
            SWFFilter.drawnPasses(Int(min(max(number("quality"), 0), 15)))
        }

        func color(_ name: String, alpha: String) -> SWFColor {
            let rgb = Int(min(max(number(name), 0), 16_777_215))
            return SWFColor(
                red: UInt8(rgb >> 16 & 255), green: UInt8(rgb >> 8 & 255), blue: UInt8(rgb & 255),
                alpha: UInt8((min(max(number(alpha), 0), 1) * 255).rounded())
            )
        }

        func shadow(color name: String, alpha: String) -> SWFShadowFilter {
            var shadow = SWFShadowFilter(color: color(name, alpha: alpha))
            shadow.blurX = number("blurX")
            shadow.blurY = number("blurY")
            shadow.angle = number("angle") * .pi / 180
            shadow.distance = number("distance")
            shadow.strength = number("strength")
            shadow.isKnockout = flag("knockout")
            shadow.passes = passes
            return shadow
        }
    }
}
