// How an actor's Confidence decides whether it engages or breaks off, from the threat ratio
// of its side. See docs/skyrim/combat/strength.md#threat-ratio.

import Foundation
import OpenSkyCombatInterface
import OpenSkyGameData

nonisolated public struct CombatTemperament: Equatable, Sendable {
    /// `Confidence` actor value: 0 cowardly through 4 foolhardy.
    public var confidence: Float
    /// The strength of its side over that of its targets.
    public var strengthRatio: Float
    /// The strength below which this actor breaks off, from its nudged Confidence.
    public var breakOffStrength: Float

    /// `modifier` is a per-actor nudge in `fCombatConfidenceModifierMin` to `...Max`,
    /// so a crowd of one record does not break off at one moment.
    init(
        confidence: Float, modifier: Float = 0, strengthRatio: Float,
        settings: CombatAISettings = .vanilla
    ) {
        self.confidence = confidence
        self.strengthRatio = strengthRatio
        breakOffStrength = settings.breakOffStrength(confidence: confidence + modifier)
    }

    /// The race flags 2 `0x2` rule: only an actor with Aggression 0 and Confidence 0 flees
    /// instead of fighting (docs/skyrim/formats/race-data.md).
    static func fleesInsteadOfFighting(aggression: Float, confidence: Float) -> Bool {
        aggression == 0 && confidence == 0
    }

    /// Cowardly "will always flee", foolhardy "will never flee". Between them the actor
    /// breaks off below its `breakOffStrength`: 0.375 cautious, 0.15 average, 0.0375 brave.
    var breaksOff: Bool {
        if confidence >= 4 {
            return false
        }
        if confidence <= 0 {
            return true
        }
        guard strengthRatio.isFinite else { return false }
        return strengthRatio < breakOffStrength
    }
}

/// `Assistance` actor value: whom the actor joins a fight to help.
nonisolated enum CombatAssistance: Equatable, Sendable {
    case helpsNobody
    case helpsAllies
    case helpsFriendsAndAllies

    init(value: Float) {
        switch value {
        case ..<0.5: self = .helpsNobody
        case ..<1.5: self = .helpsAllies
        default: self = .helpsFriendsAndAllies
        }
    }

    /// Whether this actor helps one it regards with `reaction`, whose Aggression is
    /// `allyAggression`. Nobody helps a frenzied actor (docs/skyrim/combat/loop.md, Who an
    /// assisting actor fights).
    func helps(_ reaction: ActorReaction, allyAggression: Float = 0) -> Bool {
        guard allyAggression < AggroRadiusRule.frenzied else { return false }
        return switch self {
        case .helpsNobody: false
        case .helpsAllies: reaction == .ally
        case .helpsFriendsAndAllies: reaction == .ally || reaction == .friend
        }
    }
}
