// The `HAZD` record as the hazard runtime reads it. See docs/skyrim/formats/hazards.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

nonisolated extension HazardStore {
    /// The runtime numbers for `key`, or nil when the record is missing or has no `DATA`.
    public func spec(for key: ReferenceKey) -> HazardSpec? {
        guard
            case let .plugin(name, objectID) = key,
            let record = hazards.record(ResolvedFormID(plugin: name, objectID: objectID)),
            let properties = record.record.properties
        else { return nil }
        var spec = HazardSpec(
            hazard: key,
            name: record.record.editorID ?? key.description,
            spell: links(of: record).spell.map { ReferenceKey(resolved: $0.target) },
            radius: properties.radius * HazardSpec.unitsPerFoot,
            lifetime: properties.lifetime,
            targetInterval: properties.targetInterval,
            limit: properties.limit,
            affectsPlayerOnly: properties.affectsPlayerOnly
        )
        spec.dropsToGround = properties.dropsToGround
        spec.alignsToSurface = properties.alignsToImpactNormal
        spec.inheritsRadius = properties.inheritsRadiusFromSpell
        spec.inheritsDuration = properties.inheritsDurationFromSpell
        return spec
    }

    /// What `key` shows: its `MODL`, its light, and its sound.
    public func look(for key: ReferenceKey) -> HazardLook? {
        guard
            case let .plugin(name, objectID) = key,
            let record = hazards.record(ResolvedFormID(plugin: name, objectID: objectID))
        else { return nil }
        let links = links(of: record)
        return HazardLook(
            model: record.record.model?.path,
            light: links.light.map { ReferenceKey(resolved: $0.target) },
            sound: links.sound.map { ReferenceKey(resolved: $0.target) }
        )
    }
}
