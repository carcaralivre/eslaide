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

/// Follows a slide after it starts, to tell a finger sliding along the edge
/// from one that is circling or curving away, which is just moving around the
/// trackpad.
struct SlideTrace {
    enum Verdict: Equatable {
        case alongTheEdge
        /// Not a slide after all. `early`: it turned so soon that it never was
        /// one, so whatever it changed should be put back.
        case strayed(early: Bool)
    }

    // Distances are fractions of the trackpad's width in both directions, so
    // that a circle under the finger is a circle here too.
    private static let heightToWidth: Float = 1 / 1.6
    /// Shorter movements are added up first, so a resting finger's tremble
    /// doesn't count.
    private static let grain: Float = 0.008
    /// How much of the latest movement is judged.
    private static let window: Float = 0.2
    /// Sideways movement always allowed, and beyond that, how much of it there
    /// may be for each bit of movement along the edge. A thumb's natural arc
    /// stays well under this; a circle goes over it before a quarter turn is done.
    private static let slack: Float = 0.045
    private static let maxSlant: Float = 0.6
    /// Turning before this much movement means it was never a slide.
    private static let earlyLength: Float = 0.4

    private let edge: Edge
    private var last: Finger
    private var recent: [(along: Float, across: Float)] = []
    private var length: Float = 0

    /// - Parameter start: where the finger landed.
    init(edge: Edge, start: Finger) {
        self.edge = edge
        last = start
    }

    mutating func follow(_ finger: Finger) -> Verdict {
        let dx = abs(finger.x - last.x)
        let dy = abs(finger.y - last.y) * Self.heightToWidth
        guard max(dx, dy) >= Self.grain else { return .alongTheEdge }
        last = finger

        recent.append(edge.isVertical ? (along: dy, across: dx) : (along: dx, across: dy))
        length += dx + dy
        while let first = recent.first, recent.count > 1,
              recent.reduce(0, { $0 + $1.along + $1.across }) - first.along - first.across >= Self.window {
            recent.removeFirst()
        }

        let along = recent.reduce(0) { $0 + $1.along }
        let across = recent.reduce(0) { $0 + $1.across }
        guard across >= Self.slack, across >= along * Self.maxSlant else { return .alongTheEdge }
        return .strayed(early: length <= Self.earlyLength)
    }
}
