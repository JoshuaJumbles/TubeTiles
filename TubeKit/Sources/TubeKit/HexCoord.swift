import Foundation

/// A cell on the grid of flat-top hexes that mazes are built on.
///
/// Axial coordinates: `q` counts columns to the right, and `r` counts cells
/// down within a column. Stepping across edge 0 goes straight up.
public struct HexCoord: Hashable, Sendable, Codable, Comparable {
    public var q: Int
    public var r: Int

    public init(q: Int, r: Int) {
        self.q = q
        self.r = r
    }

    public static let origin = HexCoord(q: 0, r: 0)

    private static let steps: [(q: Int, r: Int)] = [
        (0, -1), (1, -1), (1, 0), (0, 1), (-1, 1), (-1, 0),
    ]

    /// The cell on the other side of the given edge.
    public func neighbour(across edge: Int) -> HexCoord {
        let step = Self.steps[edge]
        return HexCoord(q: q + step.q, r: r + step.r)
    }

    /// Centre of the cell, in units of the tile circumradius.
    public var center: Point {
        Point(x: 1.5 * Double(q), y: (3.0).squareRoot() * (Double(r) + Double(q) / 2))
    }

    /// How many cells from the origin: the ring this cell sits on.
    public var ring: Int {
        max(abs(q), abs(r), abs(q + r))
    }

    /// Where the cell lands when the whole grid is flipped and turned about
    /// the origin, using the same convention as tiles.
    public func transformed(by transform: TileTransform) -> HexCoord {
        var q = q
        var r = r
        if transform.mirrored {
            (q, r) = (-q, r + q)
        }
        for _ in 0..<transform.turns {
            (q, r) = (-r, q + r)
        }
        return HexCoord(q: q, r: r)
    }

    public static func < (lhs: HexCoord, rhs: HexCoord) -> Bool {
        (lhs.q, lhs.r) < (rhs.q, rhs.r)
    }
}

/// A symmetry the maze keeps as it grows. Every placement and removal is
/// repeated at each image of the cell.
/// What a symmetric maze keeps the same in a cell that the symmetry maps
/// onto itself: the centre under a turn, or a cell on the mirror line.
public enum SymmetryMatch: String, CaseIterable, Sendable, Codable {
    /// The tile's pipes. It has to look the same turned or flipped.
    case paths
    /// Only the ports its pipes leave by. The pipes inside may differ, so
    /// far more tiles qualify, each in any turn that fits.
    case ports
}

public enum Symmetry: String, CaseIterable, Sendable, Codable {
    case none
    /// Left and right halves mirror each other.
    case mirror
    /// Looks the same after a half turn.
    case half
    /// Looks the same after a third of a turn.
    case third
    /// Looks the same after a sixth of a turn.
    case sixth
    /// Looks the same after a quarter of a turn. Grids of squares and of
    /// Cairo pentagons can keep it.
    case quarter

    /// The transforms of a hex grid that leave a maze with this symmetry
    /// unchanged. Other grids are asked through their `Tiling`.
    public var transforms: [TileTransform] {
        switch self {
        case .none: [.identity]
        case .mirror: [.identity, TileTransform(mirrored: true)]
        case .half: [.identity, TileTransform(turns: 3)]
        case .third: [0, 2, 4].map { TileTransform(turns: $0) }
        case .sixth: (0..<6).map { TileTransform(turns: $0) }
        // A hex grid has no quarter turn.
        case .quarter: [.identity]
        }
    }
}
