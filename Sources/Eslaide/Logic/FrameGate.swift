/// Lets through only the touches that may become a slide.
///
/// Trackpads report around a hundred frames a second while touched, and nearly
/// all of that is ordinary pointer use. Those frames stop here, on the trackpad's
/// own thread, instead of waking the main thread each time.
struct FrameGate {
    /// Per trackpad with fingers down: whether this touch is being let through.
    private var touching: [Int32: Bool] = [:]
    private let width: Float

    /// - Parameter width: the widest an edge can be.
    init(width: Float) { self.width = width }

    /// - Parameter first: the first finger on the trackpad, if any.
    mutating func lets(_ first: Finger?, count: Int, from device: Int32) -> Bool {
        guard let first, count > 0 else {
            // The lift-off ends a touch that was let through.
            return touching.removeValue(forKey: device) == true
        }
        if let open = touching[device] { return open }
        let open = count == 1 && !Edge.containing(x: first.x, y: first.y, width: width).isEmpty
        touching[device] = open
        return open
    }
}
