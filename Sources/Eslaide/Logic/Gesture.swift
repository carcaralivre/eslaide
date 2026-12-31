/// The trackpad edges Eslaide listens to.
enum Edge: String, CaseIterable, Identifiable {
    case left, right, top, bottom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Esquerda"
        case .right: return "Direita"
        case .top: return "Topo"
        case .bottom: return "Embaixo"
        }
    }

    /// Side edges slide up/down; the top and bottom edges slide left/right.
    var isVertical: Bool { self == .left || self == .right }

    /// The trackpad is wider than tall: the top and bottom edges get a taller
    /// band so they feel as wide as the side edges under the finger.
    private static let horizontalBandScale: Float = 1.6

    /// Edges whose band contains this point (0…1, origin bottom-left).
    static func containing(x: Float, y: Float, width: Float) -> [Edge] {
        var result: [Edge] = []
        if x <= width { result.append(.left) }
        if x >= 1 - width { result.append(.right) }
        if y >= 1 - width * horizontalBandScale { result.append(.top) }
        if y <= width * horizontalBandScale { result.append(.bottom) }
        return result
    }
}

/// A finger sample copied out of the MultitouchSupport callback.
struct Finger {
    let id: Int32
    let x: Float
    let y: Float
    /// Contact size as the trackpad reports it: total pressure area and the
    /// ellipse axes. A palm is much bigger than a fingertip.
    var size: Float = 0
    var major: Float = 0
    var minor: Float = 0
}

/// A finger that landed on an edge and may be starting a slide.
struct SlideCandidate {
    enum Verdict: Equatable {
        case waiting
        /// This touch can never become a slide.
        case rejected
        case palm
        case slide(Edge)
    }

    /// Movement along the edge needed before a slide engages.
    private static let engageDistance: Float = 0.018
    /// The same for `firm` edges, and how much of that movement may be sideways.
    private static let firmDistance: Float = 0.05
    private static let firmDrift: Float = 0.5
    /// Movement across the edge that rules a touch out.
    private static let rejectDistance: Float = 0.05

    // Palm rejection, calibrated on a MacBook trackpad: fingertips measured
    // major axis 8.9–12.4 and size 0.4–1.2 when a slide starts; palms resting
    // on the edge measured major 18.6–25.2 and size 1.8–5.2. A touch this big
    // before the slide engages is a palm, not a finger.
    private static let palmMajorAxis: Float = 15.5
    private static let palmSize: Float = 2.5

    let start: Finger
    let edges: [Edge]
    /// Edges that need a longer, straighter slide, so a stray touch doesn't
    /// change them.
    var firm: Set<Edge> = []

    func verdict(for fingers: [Finger]) -> Verdict {
        guard fingers.count == 1, let f = fingers.first, f.id == start.id else { return .rejected }
        if f.major >= Self.palmMajorAxis || f.size >= Self.palmSize { return .palm }

        let dx = abs(f.x - start.x)
        let dy = abs(f.y - start.y)
        let vertical = dy >= dx
        let distance = max(dx, dy)
        guard distance >= Self.engageDistance else { return .waiting }
        if let edge = edges.first(where: { $0.isVertical == vertical }) {
            guard firm.contains(edge) else { return .slide(edge) }
            guard distance >= Self.firmDistance else { return .waiting }
            return min(dx, dy) <= distance * Self.firmDrift ? .slide(edge) : .rejected
        }
        return distance >= Self.rejectDistance ? .rejected : .waiting
    }
}
