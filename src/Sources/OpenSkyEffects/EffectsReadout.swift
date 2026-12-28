// The text of the image-space and visual-effect readouts, kept out of the
// readouts so a unit test can pin it.

import Foundation
import OpenSkyFormatsESM
public import OpenSkyRenderCore
import OpenSkyRendering

nonisolated public enum EffectsReadout {
    /// Rows shown per list; the rest are counted.
    static let listedRows = 6

    static func imageSpace(_ state: ImageSpaceState, eye: EyeAdaptation) -> String {
        let baseline = state.forcedBaseline.map { "\($0.record.editorID ?? "forced") (forced)" }
            ?? state.baseline.dominantName
        let sources = state.baseline.sources
            .map { "\($0.name) \(Int(($0.weight * 100).rounded()))%" }
            .joined(separator: ", ")
        let values = state.current
        var lines = [
            "Baseline: \(baseline)",
            "Sources: \(sources.isEmpty ? "none" : sources)",
            "Saturation \(number(values.saturation)) · brightness \(number(values.brightness))"
                + " · contrast \(number(values.contrast))",
            "Tint: \(number(values.tint.x)) \(number(values.tint.y)) \(number(values.tint.z))"
                + " at \(number(values.tint.w))",
            toneMapping(state.toneMapping, eye: eye, hdr: values.hdr),
            "Modifiers: \(state.modifiers.instances.count)"
        ]
        lines += state.modifiers.instances.prefix(listedRows).map { instance in
            let left = instance.remaining.map { "\(number($0)) s left" } ?? "looping"
            return "  \(instance.name) × \(number(instance.strength)), \(left)"
        }
        if !state.passEnabled {
            lines.append("Pass: off")
        }
        return lines.joined(separator: "\n")
    }

    public static func toneMapping(
        _ state: ToneMappingState, eye: EyeAdaptation, hdr: ImageSpaceHDR
    ) -> String {
        guard state.enabled else { return "Tone mapping: off" }
        let exposure = number(eye.exposure)
        let scene = eye.measuredLuminance.map(number) ?? "-"
        let adapted = eye.adaptedLuminance.map(number) ?? "-"
        return "Tone mapping: white \(number(hdr.white)) · exposure \(exposure)"
            + " · scene \(scene) · eye \(adapted)"
    }

    static func visualEffects(_ snapshot: VisualEffectSnapshot) -> String {
        var lines = [
            "Effects: \(snapshot.instances.count) live · \(snapshot.attachedTotal) attached"
                + " · \(snapshot.failedModels) bad models",
            "Spell hit: \(snapshot.lastSpellHit)"
        ]
        lines += snapshot.instances.prefix(listedRows).map(line)
        if snapshot.instances.count > listedRows {
            lines.append("  and \(snapshot.instances.count - listedRows) more")
        }
        return lines.joined(separator: "\n")
    }

    static func line(_ instance: VisualEffectInstance) -> String {
        let anchor = switch instance.anchor {
        case let .actor(key): key == .player ? "player" : key.description
        case let .node(key, node): "\(key == .player ? "player" : key.description) \(node)"
        case .point: "a point"
        case .surface: "a surface"
        case .facing: "a muzzle"
        case let .weapon(key, hold):
            (key == .player ? "player weapon" : "weapon of \(key.description)")
                + (hold == .offHand ? " (left hand)" : "")
        }
        let left = instance.duration.map { "\(number(max(0, $0 - instance.elapsed))) s left" }
            ?? "lasting"
        return "  \(instance.spec.name) on \(anchor), \(left)"
    }

    private static func number(_ value: Float) -> String {
        unsafe String(format: "%.2f", value)
    }
}
