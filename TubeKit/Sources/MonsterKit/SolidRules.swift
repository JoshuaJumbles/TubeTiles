import TubeKit

extension SolidEdge {
    /// Limbs through this edge: stretches inside the solid with outside on
    /// both sides of them, so the solid pokes out through the edge.
    public var limbCount: Int { runs(inside: true) }

    /// Notches in this edge: stretches outside the solid with inside on
    /// both sides of them.
    public var notchCount: Int { runs(inside: false) }

    /// How many crossings the edge has.
    public var crossingCount: Int { pattern.nonzeroBitCount }

    /// Runs of one state that touch neither corner of the edge.
    private func runs(inside: Bool) -> Int {
        // The state of each run of like pieces, in order.
        var states: [Bool] = []
        for piece in pieces where states.last != piece { states.append(piece) }
        return states.dropFirst().dropLast().filter { $0 == inside }.count
    }
}

extension SolidCode {
    public var limbCount: Int { (0..<edgeCount).reduce(0) { $0 + edge($1).limbCount } }
    public var notchCount: Int { (0..<edgeCount).reduce(0) { $0 + edge($1).notchCount } }
}

/// Limits on which tiles are worth drawing. The full set of tiles grows too
/// fast to draw, so a sheet is picked from the tiles that pass these.
public struct SolidRules: Hashable, Sendable, Codable {
    /// The most limbs a tile may have, over all its edges.
    public var maxLimbs: Int
    /// The most notches a tile may have.
    public var maxNotches: Int

    public init(maxLimbs: Int = 1, maxNotches: Int = 0) {
        self.maxLimbs = maxLimbs
        self.maxNotches = maxNotches
    }

    public func allows(_ code: SolidCode) -> Bool {
        code.limbCount <= maxLimbs && code.notchCount <= maxNotches
    }
}
