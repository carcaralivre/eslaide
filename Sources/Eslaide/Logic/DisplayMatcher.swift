/// Works out which video output each external monitor is plugged into.
enum DisplayMatcher {
    /// - Parameters:
    ///   - displays: external displays, with where macOS says each one is attached
    ///     (nil when it doesn't say, like for AirPlay and other virtual displays).
    ///   - outputs: where each video output is attached.
    /// - Returns: for each display that could be identified, its index in `outputs`.
    ///   Displays in doubt are left out, so the wrong monitor is never changed.
    static func match(displays: [(id: UInt32, location: String?)], outputs: [String?]) -> [UInt32: Int] {
        var result: [UInt32: Int] = [:]
        for display in displays {
            guard let location = display.location else { continue }
            let hits = outputs.indices.filter { outputs[$0] == location }
            let twins = displays.filter { $0.location == location }
            if hits.count == 1, twins.count == 1 { result[display.id] = hits[0] }
        }
        // One monitor and one output left can only belong together.
        let left = displays.filter { result[$0.id] == nil }
        let real = left.filter { $0.location != nil }
        let candidates = real.isEmpty ? left : real
        let free = outputs.indices.filter { !result.values.contains($0) }
        if candidates.count == 1, free.count == 1 { result[candidates[0].id] = free[0] }
        return result
    }
}
