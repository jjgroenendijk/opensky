// The critical bands of hearing (the Bark scale). Both sound codecs of the game divide
// their spectrum at these frequencies.

nonisolated enum CriticalBands {
    /// The upper edge of each band in hertz. The last one is not on the published scale; the
    /// codecs use it to cover the rest of the spectrum.
    static let upperEdges = [
        100, 200, 300, 400, 510, 630, 770, 920, 1080, 1270, 1480, 1720, 2000, 2320, 2700, 3150,
        3700, 4400, 5300, 6400, 7700, 9500, 12000, 15500, 24500
    ]
}
