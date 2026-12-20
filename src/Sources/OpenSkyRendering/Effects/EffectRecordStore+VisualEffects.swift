// Resolves the records a visual effect can be built from into one look: an
// `RFCT` names an `ARTO` model and an `EFSH` membrane; an `EFSH`, `ARTO`, or
// `ADDN` alone gives half of that. See docs/opensky/rendering/visual-effects.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

nonisolated extension EffectRecordStore {
    /// The look of an `RFCT`, `EFSH`, `ADDN`, or `ARTO`, or nil for any other record or an
    /// effect that would draw nothing.
    public func visualEffectSpec(_ key: ReferenceKey) -> VisualEffectSpec? {
        var spec: VisualEffectSpec? = switch recordType(key).map({ "\($0)" }) {
        case "RFCT":
            visualEffects.record(key).map { resolved in
                VisualEffectSpec(
                    name: resolved.record.editorID ?? "\(key)",
                    artModel: resolve(resolved.record.effectArt, from: resolved)
                        .flatMap(artModel),
                    membrane: resolve(resolved.record.shader, from: resolved).flatMap(membrane),
                    attachesToCamera: resolved.record.attachesToCamera,
                    inheritsRotation: resolved.record.inheritsRotation,
                    facesTarget: resolved.record.facesTarget
                )
            }
        case "EFSH":
            effectShaders.record(key).map {
                VisualEffectSpec(
                    name: $0.record.editorID ?? "\(key)", artModel: nil,
                    membrane: MembraneLook(shader: $0.record)
                )
            }
        case "ADDN":
            addonNodes.record(key).map {
                VisualEffectSpec(
                    name: $0.record.editorID ?? "\(key)", artModel: $0.record.model?.path,
                    membrane: nil
                )
            }
        case "ARTO":
            artObjects.record(key).map {
                VisualEffectSpec(
                    name: $0.record.editorID ?? "\(key)", artModel: $0.record.modelPath,
                    membrane: nil
                )
            }
        default:
            nil
        }
        spec?.particles = particleShader(of: key).flatMap(EffectShaderParticleLook.init(shader:))
        return spec?.isVisible == true ? spec : nil
    }

    /// The `EFSH` whose particles an `RFCT` or an `EFSH` plays.
    private func particleShader(of key: ReferenceKey) -> EffectShader? {
        switch recordType(key).map({ "\($0)" }) {
        case "RFCT":
            visualEffects.record(key).flatMap { resolved in
                resolve(resolved.record.shader, from: resolved)
                    .flatMap { effectShaders.record($0)?.record }
            }
        case "EFSH": effectShaders.record(key)?.record
        default: nil
        }
    }

    private func artModel(_ key: ReferenceKey) -> String? {
        artObjects.record(key)?.record.modelPath
    }

    private func membrane(_ key: ReferenceKey) -> MembraneLook? {
        effectShaders.record(key).flatMap { MembraneLook(shader: $0.record) }
    }
}
