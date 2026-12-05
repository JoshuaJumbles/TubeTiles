import Foundation
import TubeKit

/// A drawn tile put on the grid: which drawing, and how it is flipped and
/// turned from the way it was drawn.
public struct TilePlacement: Hashable, Sendable, Codable {
    /// The drawing, or nil for the empty tile, which needs no picture.
    public var drawing: UUID?
    public var transform: TileTransform
    /// The tile as it sits on the grid, after the transform.
    public var code: SolidCode

    public init(drawing: UUID?, transform: TileTransform, code: SolidCode) {
        self.drawing = drawing
        self.transform = transform
        self.code = code
    }
}

/// A grid of hexagons filled from a library of drawn tiles.
public struct MonsterComposition: Hashable, Sendable, Codable {
    public var portsPerEdge: Int
    /// How many rings of cells surround the middle one.
    public var rings: Int
    public var placed: [HexCoord: TilePlacement]
    /// Cells no drawn tile fits, each with the tile that would, as it would
    /// sit on the grid.
    public var gaps: [HexCoord: SolidCode]

    public init(
        portsPerEdge: Int, rings: Int,
        placed: [HexCoord: TilePlacement] = [:], gaps: [HexCoord: SolidCode] = [:]
    ) {
        self.portsPerEdge = portsPerEdge
        self.rings = rings
        self.placed = placed
        self.gaps = gaps
    }

    /// Every cell of the grid, in a fixed order.
    public var cells: [HexCoord] { Self.cells(rings: rings) }

    public static func cells(rings: Int) -> [HexCoord] {
        var result: [HexCoord] = []
        for q in -rings...rings {
            for r in max(-rings, -q - rings)...min(rings, -q + rings) {
                result.append(HexCoord(q: q, r: r))
            }
        }
        return result
    }

    /// A tile the composition is missing, and how many gaps it would fill.
    public struct Wanted: Identifiable, Hashable, Sendable {
        public var code: SolidCode
        public var count: Int
        public var id: SolidCode { code }
    }

    /// The missing tiles, most needed first. Turns of a tile count as one,
    /// and flips too when drawings may be flipped.
    public func wanted(flipping: Bool) -> [Wanted] {
        var counts: [SolidCode: Int] = [:]
        for code in gaps.values {
            counts[flipping ? code.canonical : code.turned, default: 0] += 1
        }
        return counts.map { Wanted(code: $0.key, count: $0.value) }.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            if lhs.code.crossingCount != rhs.code.crossingCount {
                return lhs.code.crossingCount < rhs.code.crossingCount
            }
            return SolidCode.precedes(lhs.code, rhs.code)
        }
    }
}

/// Fills a grid with drawn tiles so that neighbours agree along every edge.
public enum MonsterFill {
    public struct Settings: Hashable, Sendable, Codable {
        /// Rings of cells round the middle one.
        public var rings: Int
        /// Whether a drawing may be used mirrored.
        public var allowsFlips: Bool
        /// Whether the rim of the grid is kept outside every solid, so no
        /// solid is cut off by it.
        public var closesRim: Bool
        /// How often the empty tile is taken where it fits, from 0 to 1.
        public var emptiness: Double

        public init(rings: Int = 3, allowsFlips: Bool = true, closesRim: Bool = true, emptiness: Double = 0.25) {
            self.rings = rings
            self.allowsFlips = allowsFlips
            self.closesRim = closesRim
            self.emptiness = emptiness
        }
    }

    /// Fills the grid several times over and keeps the try with the fewest
    /// gaps. The same seed gives the same result.
    public static func fill(
        from library: MonsterLibrary, settings: Settings, seed: UInt64, attempts: Int = 12
    ) -> MonsterComposition {
        var solver = Solver(library: library, settings: settings)
        var generator = SeededGenerator(seed: seed)
        var best: MonsterComposition?
        for _ in 0..<max(1, attempts) {
            let result = solver.attempt(using: &generator)
            if best == nil || result.gaps.count < best!.gaps.count { best = result }
            if result.gaps.isEmpty { break }
        }
        return best!
    }
}

/// A small repeatable random number generator (SplitMix64).
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private struct Solver {
    /// A tile in one placement, with every drawing and transform that
    /// gives it.
    struct Option {
        var code: SolidCode
        /// Each edge as a small number: its crossings and starting side.
        var edges: [Int]
        var sources: [(drawing: UUID?, transform: TileTransform)]
    }

    let settings: MonsterFill.Settings
    let ports: Int
    let cells: [HexCoord]
    let inGrid: Set<HexCoord>
    var options: [Option] = []
    var emptyOption = 0
    /// Options that fit a set of edge demands, worked out once each.
    var fitting: [[Int]: [Int]] = [:]

    static let sides = HexGeometry.edgeCount
    static let free = -1

    init(library: MonsterLibrary, settings: MonsterFill.Settings) {
        self.settings = settings
        ports = library.portsPerEdge
        cells = MonsterComposition.cells(rings: settings.rings)
        inGrid = Set(cells)

        let transforms = settings.allowsFlips
            ? TileTransform.all(sides: Self.sides)
            : SolidCode.turns(sides: Self.sides)
        var index: [SolidCode: Int] = [:]
        func add(_ code: SolidCode, drawing: UUID?, transform: TileTransform) {
            if let found = index[code] {
                options[found].sources.append((drawing, transform))
            } else {
                index[code] = options.count
                options.append(Option(
                    code: code,
                    edges: (0..<Self.sides).map { Self.key(code.edge($0)) },
                    sources: [(drawing, transform)]
                ))
            }
        }
        // The empty tile needs no drawing. If one was drawn anyway, the
        // drawings are used and the bare one is dropped below.
        let empty = SolidCode(portsPerEdge: ports, stretches: Array(repeating: false, count: ports * Self.sides))
        add(empty, drawing: nil, transform: .identity)
        for drawing in library.drawings {
            guard let code = library.code(of: drawing) else { continue }
            var seen: Set<SolidCode> = []
            for transform in transforms {
                let placed = code.transformed(by: transform)
                // A tile with symmetry lands on the same code more than
                // once; one way of placing each drawing is enough.
                if seen.insert(placed).inserted {
                    add(placed, drawing: drawing.id, transform: transform)
                }
            }
        }
        emptyOption = 0
        if options[0].sources.count > 1 { options[0].sources.removeFirst() }
    }

    static func key(_ edge: SolidEdge) -> Int {
        edge.pattern | (edge.startsInside ? 1 << edge.portsPerEdge : 0)
    }

    static func edge(_ key: Int, ports: Int) -> SolidEdge {
        SolidEdge(portsPerEdge: ports, pattern: key & ((1 << ports) - 1), startsInside: key >> ports != 0)
    }

    /// What each edge of a cell must show, given the tiles round it.
    func demands(at cell: HexCoord, chosen: [HexCoord: Int]) -> [Int] {
        (0..<Self.sides).map { edge in
            let neighbour = cell.neighbour(across: edge)
            if !inGrid.contains(neighbour) {
                return settings.closesRim ? 0 : Self.free
            }
            guard let option = chosen[neighbour] else { return Self.free }
            let touching = options[option].edges[(edge + Self.sides / 2) % Self.sides]
            return Self.key(Self.edge(touching, ports: ports).facing)
        }
    }

    mutating func fits(_ demands: [Int]) -> [Int] {
        if let known = fitting[demands] { return known }
        let result = options.indices.filter { index in
            zip(options[index].edges, demands).allSatisfy { $1 == Self.free || $0 == $1 }
        }
        fitting[demands] = result
        return result
    }

    mutating func attempt(using generator: inout SeededGenerator) -> MonsterComposition {
        var chosen: [HexCoord: Int] = [:]
        var gaps: Set<HexCoord> = []
        var open = cells
        var uses: [UUID: Int] = [:]
        var placed: [HexCoord: TilePlacement] = [:]

        while !open.isEmpty {
            // Take the cell with the fewest tiles that fit, so the tight
            // spots are settled while there is still room round them.
            var tightest: [Int] = []
            var fewest = Int.max
            for (index, cell) in open.enumerated() {
                let count = fits(demands(at: cell, chosen: chosen)).count
                if count < fewest {
                    fewest = count
                    tightest = [index]
                } else if count == fewest {
                    tightest.append(index)
                }
            }
            let cell = open.remove(at: tightest.randomElement(using: &generator)!)
            let candidates = fits(demands(at: cell, chosen: chosen))
            guard !candidates.isEmpty else {
                gaps.insert(cell)
                continue
            }

            // Prefer tiles that leave every open neighbour something to
            // take.
            let neighbours = (0..<Self.sides)
                .map { cell.neighbour(across: $0) }
                .filter { inGrid.contains($0) && chosen[$0] == nil && !gaps.contains($0) }
            var kind: [Int] = []
            for candidate in candidates {
                chosen[cell] = candidate
                var leavesRoom = true
                for neighbour in neighbours where fits(demands(at: neighbour, chosen: chosen)).isEmpty {
                    leavesRoom = false
                    break
                }
                if leavesRoom { kind.append(candidate) }
            }
            chosen[cell] = nil
            let pool = kind.isEmpty ? candidates : kind

            let solid = pool.filter { $0 != emptyOption }
            let pick: Int
            if solid.isEmpty {
                pick = emptyOption
            } else if solid.count < pool.count, Double.random(in: 0..<1, using: &generator) < settings.emptiness {
                pick = emptyOption
            } else {
                pick = solid.randomElement(using: &generator)!
            }
            chosen[cell] = pick

            // Among the drawings of the tile, take one used least so far.
            let sources = options[pick].sources
            let least = sources.map { $0.drawing.map { uses[$0, default: 0] } ?? 0 }.min() ?? 0
            let source = sources
                .filter { ($0.drawing.map { uses[$0, default: 0] } ?? 0) == least }
                .randomElement(using: &generator)!
            if let drawing = source.drawing { uses[drawing, default: 0] += 1 }
            placed[cell] = TilePlacement(drawing: source.drawing, transform: source.transform, code: options[pick].code)
        }

        var wanted: [HexCoord: SolidCode] = [:]
        for gap in gaps {
            wanted[gap] = missingTile(at: gap, chosen: chosen)
        }
        return MonsterComposition(portsPerEdge: ports, rings: settings.rings, placed: placed, gaps: wanted)
    }

    /// The simplest tile that would fill a gap: it shows what each placed
    /// neighbour asks for, and crosses the rim as little as it can along
    /// edges nothing asks anything of.
    func missingTile(at cell: HexCoord, chosen: [HexCoord: Int]) -> SolidCode {
        let demands = demands(at: cell, chosen: chosen)
        let asked = demands.map { $0 == Self.free ? nil : Self.edge($0, ports: ports) }
        guard let first = asked.firstIndex(where: { $0 != nil }) else {
            return SolidCode(portsPerEdge: ports, stretches: Array(repeating: false, count: ports * Self.sides))
        }
        // Walk the rim from an edge that is asked for, carrying the side
        // each edge ends on round to the next.
        var pieces = [[Bool]](repeating: [], count: Self.sides)
        var inside = asked[first]!.startsInside
        for step in 0..<Self.sides {
            let edge = (first + step) % Self.sides
            if let demand = asked[edge] {
                pieces[edge] = demand.pieces
            } else {
                // Stay on one side, and switch at the last port only if
                // the next asked-for edge starts on the other side.
                var next = inside
                for ahead in 1..<Self.sides {
                    if let demand = asked[(edge + ahead) % Self.sides] {
                        next = demand.startsInside
                        break
                    }
                }
                let following = asked[(edge + 1) % Self.sides]
                let end = following == nil ? inside : next
                pieces[edge] = Array(repeating: inside, count: ports) + [end]
            }
            inside = pieces[edge][ports]
        }
        return SolidCode(portsPerEdge: ports, stretches: pieces.flatMap { $0.prefix(ports) })
    }
}
