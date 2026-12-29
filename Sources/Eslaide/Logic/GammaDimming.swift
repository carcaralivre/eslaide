/// A display's colour lookup table.
struct GammaTable: Equatable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]

    func scaled(by factor: Float) -> GammaTable {
        GammaTable(red: red.map { $0 * factor }, green: green.map { $0 * factor }, blue: blue.map { $0 * factor })
    }
}

/// Works out dimmed tables, always from each display's original colours.
///
/// The original is read once and kept while the display is dimmed. Reading it
/// again would pick up the already dimmed table and darken it further each time.
struct GammaDimming {
    /// Darkest the picture goes at 0 %, so the screen never turns fully black.
    static let floor: Float = 0.12

    private(set) var originals: [UInt32: GammaTable] = [:]

    mutating func table(for display: UInt32, level: Double, current: () -> GammaTable?) -> GammaTable? {
        guard let original = originals[display] ?? current() else { return nil }
        originals[display] = original
        return original.scaled(by: Self.floor + (1 - Self.floor) * Float(max(0, min(1, level))))
    }

    /// Forgets every display that isn't dimmed any more, so a new colour profile
    /// is picked up next time.
    mutating func keepOnly(_ dimmed: Set<UInt32>) {
        originals = originals.filter { dimmed.contains($0.key) }
    }
}
