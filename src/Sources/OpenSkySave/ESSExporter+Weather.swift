import OpenSkyFormatsESM
import OpenSkyFormatsESS
import OpenSkySaveInterface
import OpenSkyWorldState

nonisolated extension ESSExporter {
    /// The weather of the save, or none, which the game then picks itself.
    func weatherTable(hour: Float) -> ESSWeather {
        var table = ESSWeather(currentHour: hour)
        guard let saved = contents.weather else { return table }
        table.weather = weatherRef(saved.weather)
        table.previousWeather = weatherRef(saved.previous)
        table.chosenWeather = weatherRef(saved.chosen)
        table.overrideWeather = weatherRef(saved.override)
        table.region = weatherRef(saved.region)
        let start = (hour - saved.age).truncatingRemainder(dividingBy: 24)
        table.startHour = start < 0 ? start + 24 : start
        table.transition = saved.progress
        table.isAccelerated = saved.isAccelerated
        return table
    }

    private func weatherRef(_ key: ReferenceKey?) -> ESSRefID {
        key.flatMap { forms.ref($0) } ?? ESSRefID(raw: 0)
    }
}
