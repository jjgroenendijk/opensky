// Jail time costs skill progress: the skills with the least progress lose it first.
// See docs/skyrim/crime/jail.md#skill-loss.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
public import OpenSkyGameData

extension SkillAdvancementRuntime {
    /// Clears the progress of the `count` skills with the least progress above 0 toward
    /// their next level.
    /// - Returns: the skills that lost progress, least progress first.
    @discardableResult
    public func clearProgress(ofSkills count: Int, on holder: ActorValueHolder) -> [Int32] {
        let skills = ActorValueIdentity.firstSkillIndex ... ActorValueIdentity.lastSkillIndex
        var shares: [(skill: Int32, share: Float)] = []
        for skill in skills {
            let share = progressShare(ofSkill: skill, on: holder)
            if share > 0 {
                shares.append((skill, share))
            }
        }
        shares.sort { left, right in
            left.share != right.share ? left.share < right.share : left.skill < right.skill
        }
        let ranked = shares.prefix(max(0, count)).map(\.skill)
        for skill in ranked {
            guard let slot = ActorValueIdentity.skillAdvanceIndex(forSkill: skill) else { continue }
            values.setBase(at: slot, to: 0, on: holder)
        }
        return ranked
    }

    private func progressShare(ofSkill skill: Int32, on holder: ActorValueHolder) -> Float {
        let experience = experience(forSkill: skill, on: holder)
        let threshold = threshold(forSkill: skill, on: holder)
        return threshold > 0 ? experience / threshold : experience
    }
}
