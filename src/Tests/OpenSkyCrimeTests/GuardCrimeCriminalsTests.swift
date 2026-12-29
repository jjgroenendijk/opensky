// Who counts as a criminal: the player, and each actor an alarm made a witness fight.

import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import Testing

struct GuardCrimeCriminalsTests {
    @Test func theCriminalsAreThePlayerAndEveryAlarmTarget() {
        let witness = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
        let thief = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        var hostility = GuardCrimeHostility(
            guardFaction: nil, bounties: [:], crimeValues: [:], seeksArrest: []
        )
        #expect(hostility.criminals == [.player])
        hostility.alarmFighters = [witness: [thief], other: [thief, .player]]
        #expect(hostility.criminals == [.player, thief])
    }
}
