// The HUD notices and story events that skill and level progress raise.

import Foundation
import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyProgressionInterface

/// Part of `ProgressionCoordinator`: queues the notices the app runs once a frame.
@MainActor
final class ProgressionNotices {
    let texts: ProgressionTexts
    /// Takes `SKIL` and `LEVL`.
    private weak let storyEvents: (any StoryEventReporting)?
    private var pending: [ProgressionCommand] = []
    /// How long a waiting level stays quiet after its notice.
    private static let levelNoticeSeconds: Float = 300
    /// Play time until the next level-up notice may show.
    private var levelNoticeDelay: Float = 0

    init(texts: ProgressionTexts, storyEvents: (any StoryEventReporting)?) {
        self.texts = texts
        self.storyEvents = storyEvents
    }

    func take() -> [ProgressionCommand] {
        defer { pending = [] }
        return pending
    }

    func show(_ text: String) {
        pending.append(.showNotification(text))
    }

    func incrementStat(_ name: String) {
        pending.append(.incrementStat(name))
    }

    func report(_ report: SkillAdvanceReport, skillName: String) {
        if report.didAdvance {
            storyEvents?.reportStoryEvent(.skillIncrease(skill: report.skill))
            show(texts.skillIncreasedText(skill: skillName, level: Int(report.level)))
            let level = Int32(report.level)
            for reached in min(Int32(report.previousLevel) + 1, level) ... level {
                pending.append(.countSkillIncrease(level: reached))
            }
        }
        if let levelUp = report.levelUp {
            reportLevel(levelUp)
        }
    }

    /// The notice shows as soon as a level waits, and again every 5 minutes until none does.
    func advanceLevelNotice(by seconds: Float, levelWaits: Bool) {
        guard levelWaits else {
            levelNoticeDelay = 0
            return
        }
        levelNoticeDelay -= max(0, seconds)
        guard levelNoticeDelay <= 0 else { return }
        show(texts.levelUpAvailable)
        levelNoticeDelay = Self.levelNoticeSeconds
    }

    func reportLevel(_ report: PlayerLevelUpReport) {
        if report.didLevel {
            storyEvents?.reportStoryEvent(.levelIncrease(level: report.level))
        }
    }
}
