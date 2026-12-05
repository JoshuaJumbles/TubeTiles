import TubeKit

/// Where the outline of a solid meets the rim of a tile.
///
/// A port is either empty or crossed by the outline. Walking clockwise round
/// the rim, each crossing flips between outside the solid and inside it, so
/// the crossed ports and the state of one corner say which parts of the rim
/// are inside. Two tiles fit along an edge when their crossings meet and they
/// agree about which side is inside.
///
/// The code says nothing about the inside of the tile: how the crossings are
/// joined up is the drawing's business.
public struct SolidCode: Hashable, Sendable, Codable, CustomStringConvertible {
    /// The crossed ports, in the same form as a tube tile's occupied ports.
    public let crossings: EdgeCode
    /// Whether corner 0, where edge 0 starts, is inside the solid.
    public let startsInside: Bool

    /// Fails when the number of crossings is odd: the rim would come back
    /// round to corner 0 on the wrong side.
    public init?(crossings: EdgeCode, startsInside: Bool) {
        let total = crossings.values.reduce(0) { $0 + $1.nonzeroBitCount }
        guard total.isMultiple(of: 2) else { return nil }
        self.crossings = crossings
        self.startsInside = startsInside
    }

    private init(unchecked crossings: EdgeCode, startsInside: Bool) {
        self.crossings = crossings
        self.startsInside = startsInside
    }

    /// Builds a code from the state of every stretch of rim, clockwise from
    /// corner 0: for each edge, the stretch from its first corner to its
    /// first port, then between ports, `portsPerEdge` stretches in all. The
    /// stretch after an edge's last port runs round the corner and is the
    /// first stretch of the next edge.
    public init(portsPerEdge: Int, stretches: [Bool]) {
        precondition(portsPerEdge > 0 && stretches.count.isMultiple(of: portsPerEdge))
        let edgeCount = stretches.count / portsPerEdge
        var values = Array(repeating: 0, count: edgeCount)
        for index in stretches.indices where stretches[index] != stretches[(index + 1) % stretches.count] {
            values[index / portsPerEdge] |= 1 << (portsPerEdge - 1 - index % portsPerEdge)
        }
        self.init(
            unchecked: EdgeCode(portsPerEdge: portsPerEdge, values: values),
            startsInside: stretches[0]
        )
    }

    /// Parses the written form, for example `"o0-3-0-0-2-1"`.
    public init?(_ string: String, portsPerEdge: Int, edgeCount: Int = HexGeometry.edgeCount) {
        guard let first = string.first, first == "i" || first == "o",
              let crossings = EdgeCode(String(string.dropFirst()), portsPerEdge: portsPerEdge, edgeCount: edgeCount),
              crossings.values.allSatisfy({ (0..<(1 << portsPerEdge)).contains($0) })
        else { return nil }
        self.init(crossings: crossings, startsInside: first == "i")
    }

    public var portsPerEdge: Int { crossings.portsPerEdge }
    public var edgeCount: Int { crossings.values.count }

    /// `i` or `o` for corner 0, then the crossings one number per edge.
    public var description: String {
        (startsInside ? "i" : "o") + crossings.description
    }

    /// How many times the outline crosses the rim.
    public var crossingCount: Int {
        crossings.values.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    /// The state of every stretch of rim, in the order `init(portsPerEdge:stretches:)` takes.
    public var stretches: [Bool] {
        var result: [Bool] = []
        var inside = startsInside
        for edge in 0..<edgeCount {
            for slot in 0..<portsPerEdge {
                result.append(inside)
                if crossings.isOccupied(Port(edge: edge, slot: slot)) { inside.toggle() }
            }
        }
        return result
    }

    /// Whether each corner is inside the solid. Corner `e` is where edge `e`
    /// starts.
    public var corners: [Bool] {
        let all = stretches
        return (0..<edgeCount).map { all[$0 * portsPerEdge] }
    }

    /// One edge of the tile, read clockwise.
    public func edge(_ edge: Int) -> SolidEdge {
        SolidEdge(
            portsPerEdge: portsPerEdge,
            pattern: crossings.values[edge],
            startsInside: stretches[edge * portsPerEdge]
        )
    }

    /// The state along one edge from its first corner to its second: one
    /// more piece than it has ports.
    public func pieces(ofEdge edge: Int) -> [Bool] {
        self.edge(edge).pieces
    }

    /// The same tile with inside and outside swapped.
    public var inverted: SolidCode {
        SolidCode(unchecked: crossings, startsInside: !startsInside)
    }

    /// The code of the tile after it is flipped and turned.
    public func transformed(by transform: TileTransform) -> SolidCode {
        // A flip keeps the top edge where it is, so corners 0 and 1 swap;
        // then each turn moves every corner on by one. The corner that ends
        // up as corner 0 says how the new code starts.
        let count = edgeCount
        let source = transform.mirrored
            ? (1 + transform.turns) % count
            : (count - transform.turns) % count
        return SolidCode(
            unchecked: crossings.transformed(by: transform),
            startsInside: corners[source]
        )
    }

    /// The same tile in a standard placement: the first of the given
    /// placements in a fixed order. Tiles that are turns or flips of each
    /// other share one.
    public func canonical(under transforms: [TileTransform]) -> SolidCode {
        transforms.map { transformed(by: $0) }.min(by: Self.precedes) ?? self
    }

    /// The standard placement when the tile may be turned and flipped.
    public var canonical: SolidCode {
        canonical(under: TileTransform.all(sides: edgeCount))
    }

    /// Whether flipping the tile gives a different tile, one no turn of this
    /// one matches.
    public var isHanded: Bool {
        let turns = Self.turns(sides: edgeCount)
        let flipped = transformed(by: TileTransform(mirrored: true, sides: edgeCount))
        return canonical(under: turns) != flipped.canonical(under: turns)
    }

    /// Whether a tile showing `other` on the touching edge fits against this
    /// tile's `edge`.
    public func fits(_ other: SolidEdge, onEdge edge: Int) -> Bool {
        self.edge(edge).facing == other
    }

    static func precedes(_ lhs: SolidCode, _ rhs: SolidCode) -> Bool {
        if lhs.startsInside != rhs.startsInside { return !lhs.startsInside }
        return lhs.crossings.values.lexicographicallyPrecedes(rhs.crossings.values)
    }

    static func turns(sides: Int) -> [TileTransform] {
        (0..<sides).map { TileTransform(turns: $0, sides: sides) }
    }
}

/// One edge of a solid tile, read clockwise: its crossed ports and which
/// side the edge starts on.
public struct SolidEdge: Hashable, Sendable, Codable {
    public let portsPerEdge: Int
    /// The crossed slots as bits, slot 0 the most significant.
    public let pattern: Int
    /// Whether the edge's first corner is inside the solid.
    public let startsInside: Bool

    public init(portsPerEdge: Int, pattern: Int, startsInside: Bool) {
        self.portsPerEdge = portsPerEdge
        self.pattern = pattern
        self.startsInside = startsInside
    }

    /// Whether the edge's second corner is inside the solid.
    public var endsInside: Bool {
        startsInside != !pattern.nonzeroBitCount.isMultiple(of: 2)
    }

    /// The state along the edge from its first corner to its second.
    public var pieces: [Bool] {
        var result = [startsInside]
        for slot in 0..<portsPerEdge {
            let crossed = pattern & (1 << (portsPerEdge - 1 - slot)) != 0
            result.append(result[slot] != crossed)
        }
        return result
    }

    /// What the neighbouring tile must show on the edge that touches this
    /// one. Both tiles read their edges clockwise, so the neighbour sees
    /// this edge backwards.
    public var facing: SolidEdge {
        SolidEdge(
            portsPerEdge: portsPerEdge,
            pattern: EdgeCode.reversed(pattern, width: portsPerEdge),
            startsInside: endsInside
        )
    }
}

extension SolidCode {
    /// Every tile there is for a port count, each once: tiles that are turns
    /// of each other count as one, and flips too when `flipping` is true.
    ///
    /// The number grows very fast: 13 for one port on a hexagon, 414 for
    /// two, 22,284 for three. Meant for one or two ports.
    public static func distinct(
        portsPerEdge: Int, edgeCount: Int = HexGeometry.edgeCount, flipping: Bool = true
    ) -> [SolidCode] {
        let transforms = flipping ? TileTransform.all(sides: edgeCount) : turns(sides: edgeCount)
        let length = portsPerEdge * edgeCount
        var seen: Set<SolidCode> = []
        var result: [SolidCode] = []
        for bits in 0..<(1 << length) {
            let code = SolidCode(
                portsPerEdge: portsPerEdge,
                stretches: (0..<length).map { bits & (1 << $0) != 0 }
            )
            let standard = code.canonical(under: transforms)
            if seen.insert(standard).inserted { result.append(standard) }
        }
        return result.sorted { lhs, rhs in
            if lhs.crossingCount != rhs.crossingCount { return lhs.crossingCount < rhs.crossingCount }
            return precedes(lhs, rhs)
        }
    }
}
