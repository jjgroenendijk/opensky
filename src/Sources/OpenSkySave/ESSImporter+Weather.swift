// The weather of a Skyrim save. As in the game's load, a form that is missing or of another
// type becomes empty (docs/skyrim/formats/ess.md#weather-table).

import OpenSkyFormatsESM
import OpenSkyFormatsESS
import OpenSkyWorldState

nonisolated extension ESSImporter {
    func importWeather() {
        let table: ESSWeather
        let worldspace: ESSRefID?
        do {
            guard let decoded = try file.weather() else { return }
            table = decoded
            worldspace = try file.playerLocation()?.worldspace
        } catch {
            report.update("weather") { $0.skip("weather table: \(error)") }
            return
        }
        let age = (table.currentHour - table.startHour).truncatingRemainder(dividingBy: 24)
        var result = SavedWeather(
            weather: weatherForm(table.weather, "WTHR"), age: age < 0 ? age + 24 : age,
            progress: table.transition, isAccelerated: table.isAccelerated
        )
        result.previous = weatherForm(table.previousWeather, "WTHR")
        result.chosen = weatherForm(table.chosenWeather, "WTHR")
        result.override = weatherForm(table.overrideWeather, "WTHR")
        result.region = weatherForm(table.region, "REGN")
        result.worldspace = worldspace.flatMap { weatherForm($0, "WRLD") }
        weather = result
        for _ in table.effects {
            report.update("weather") { $0.skip("an effect, which the load starts again") }
        }
    }

    private func weatherForm(_ ref: ESSRefID, _ signature: String) -> ReferenceKey? {
        switch form(ref, signature: [signature]) {
        case let .success(form):
            report.update("weather") { $0.imported += 1 }
            return ReferenceKey(resolved: form)
        case .failure(.null):
            return nil
        case let .failure(reason):
            report.update("weather") { $0.drop(reason.description) }
            return nil
        }
    }
}
