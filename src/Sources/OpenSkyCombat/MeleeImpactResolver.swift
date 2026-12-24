// The impact a landed swing plays. It reuses the footstep chain with one link
// changed: WEAP INAM -> IPDS -> IPCT for the material -> SNDR. Every link is
// optional; a missing one gives a silent hit, never a throw. The IPCT also names
// the model and decal the hit leaves. See docs/skyrim/combat/melee.md.

import Foundation
public import OpenSkyAudio
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import simd

/// Walks a weapon's INAM to the sound one hit plays.
///
/// A thin reader over the record indexes `FootstepStore` already builds, so a
/// session that can play footsteps can play hit impacts with no second load.
nonisolated public struct MeleeImpactResolver: Sendable {
    private let impactDataSets: [UInt32: ImpactDataSet]
    private let impacts: [UInt32: Impact]
    private let materialParents: MaterialParents

    /// Reads the indexes straight off the footstep store, which is where IPDS
    /// and IPCT already live.
    public init(footsteps: FootstepStore) {
        impactDataSets = footsteps.impactDataSets
        impacts = footsteps.impacts
        materialParents = footsteps.materialParents
    }

    /// The sound `weapon` plays when it lands on `material`, or nil where a link is
    /// missing.
    /// - Parameters:
    ///   - weapon: the swing profile; its `impactDataSet` is the WEAP INAM.
    ///   - material: the MATT type struck, tried with its parents, or nil for the
    ///     table's default entry.
    func resolve(weapon: MeleeWeaponProfile, material: FormID?) -> ResolvedMeleeImpact? {
        weapon.impactDataSet.flatMap { resolve(dataSet: $0, material: material) }
    }

    /// The IPDS with `editorID`, matched without case.
    public func dataSet(editorID: String) -> FormID? {
        impactDataSets.values.first {
            $0.editorID?.caseInsensitiveCompare(editorID) == .orderedSame
        }?.formID
    }

    /// The impact one IPDS plays on `material`, as Papyrus `PlayImpactEffect` asks.
    public func resolve(dataSet dataSetID: FormID, material: FormID?) -> ResolvedMeleeImpact? {
        guard let impact = impact(dataSet: dataSetID, material: material), let sound = impact.sound
        else { return nil }
        return ResolvedMeleeImpact(sound: sound, impact: impact)
    }

    /// The set the blood of a hit falls back to. No plugin of the game has it, so there it
    /// shows nothing (docs/skyrim/formats/body-parts.md#blood-around-a-hit).
    static let defaultBloodSet = FormID(0x276)

    /// The impact a hit on an actor plays: the attacker's set, else the default blood set.
    func resolveHit(dataSet: FormID?, material: FormID?) -> ResolvedMeleeImpact? {
        dataSet.flatMap { resolve(dataSet: $0, material: material) }
            ?? resolve(dataSet: Self.defaultBloodSet, material: material)
    }

    /// Whether that impact leaves a particle or a decal, which the blood on the ground needs.
    func drawsBlood(dataSet: FormID?, material: FormID?) -> Bool {
        let found = dataSet.flatMap { impact(dataSet: $0, material: material) }
            ?? impact(dataSet: Self.defaultBloodSet, material: material)
        return found.map { $0.textureSet != nil || $0.model?.path.isEmpty == false } ?? false
    }

    /// The impact one IPDS gives `material`, with or without a sound. The blood spray
    /// impact has none and still leaves its decal.
    public func impact(dataSet dataSetID: FormID, material: FormID?) -> Impact? {
        guard
            let dataSet = impactDataSets[dataSetID.rawValue],
            let impactID = dataSet.impact(forFirstOf: materialParents.chain(from: material))
        else { return nil }
        return impacts[impactID.rawValue]
    }

    /// The impact one IPDS names for `material` or its parents. A material without an entry
    /// gives none (docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object).
    func namedImpact(dataSet dataSetID: FormID, material: FormID?) -> Impact? {
        impactDataSets[dataSetID.rawValue]?
            .entry(forFirstOf: materialParents.chain(from: material))
            .flatMap { impacts[$0.rawValue] }
    }
}
