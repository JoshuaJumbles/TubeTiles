import Foundation
import TubeKit

/// How tiles are laid out on a template page, in pixels. The template is
/// drawn from this and a drawn page is cut up by it, so the two cannot
/// disagree.
///
/// Each tile gets a square cell. The tile's outline, the cut line, sits in
/// the middle of it with room around for the drawing to run over.
public struct SheetLayout: Hashable, Sendable, Codable {
    /// Width of a tile across its corners, in pixels.
    public var tileWidth: Int
    public var columns: Int
    public var rows: Int

    public init(tileWidth: Int = 1024, columns: Int = 4, rows: Int = 5) {
        self.tileWidth = tileWidth
        self.columns = columns
        self.rows = rows
    }

    /// How far past the cut line a drawing should run, as a share of the
    /// tile's size.
    public static let bleed = 0.08
    /// The cell's side as a multiple of the tile's width.
    public static let cellFactor = 1.2

    /// Side of a tile's square cell.
    public var cellSize: Int { Int((Double(tileWidth) * Self.cellFactor).rounded()) }
    public var pageWidth: Int { cellSize * columns }
    public var pageHeight: Int { cellSize * rows }
    public var tilesPerPage: Int { columns * rows }

    /// Pixels per tile unit: a hexagon is two units across its corners.
    public var scale: Double { Double(tileWidth) / 2 }

    public func pageCount(for tiles: Int) -> Int {
        max(1, (tiles + tilesPerPage - 1) / tilesPerPage)
    }

    /// The top left corner of a cell, counting cells along each row from
    /// the top left of the page.
    public func cellOrigin(_ index: Int) -> (x: Int, y: Int) {
        ((index % columns) * cellSize, (index / columns) * cellSize)
    }

    /// The middle of a cell, which is the middle of its tile.
    public func cellCenter(_ index: Int) -> Point {
        let origin = cellOrigin(index)
        return Point(x: Double(origin.x) + Double(cellSize) / 2, y: Double(origin.y) + Double(cellSize) / 2)
    }
}

/// A set of tiles laid out as pages to draw on. Kept so that a drawn page
/// can be matched back to the tiles it holds.
public struct SheetTemplate: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var created: Date
    public var portsPerEdge: Int
    public var layout: SheetLayout
    /// The tiles in page order, written as `SolidCode.description`.
    public var tiles: [String]

    public init(
        id: UUID = UUID(), name: String, created: Date = Date(), portsPerEdge: Int,
        layout: SheetLayout, codes: [SolidCode]
    ) {
        self.id = id
        self.name = name
        self.created = created
        self.portsPerEdge = portsPerEdge
        self.layout = layout
        self.tiles = codes.map(\.description)
    }

    public var codes: [SolidCode] {
        tiles.compactMap { SolidCode($0, portsPerEdge: portsPerEdge) }
    }

    public var pageCount: Int { layout.pageCount(for: tiles.count) }

    /// The tiles on one page, counting pages from 0.
    public func codes(onPage page: Int) -> [SolidCode] {
        let all = codes
        let start = page * layout.tilesPerPage
        guard start < all.count else { return [] }
        return Array(all[start..<min(all.count, start + layout.tilesPerPage)])
    }
}
