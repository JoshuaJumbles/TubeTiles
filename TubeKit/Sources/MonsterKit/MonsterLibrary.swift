import Foundation
import TubeKit

/// One hand-drawn picture of a tile. The picture itself is a file kept by
/// the app under the drawing's id.
public struct TileDrawing: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    /// The tile as it was drawn, written as `SolidCode.description`. The
    /// picture is upright for this code, so it must not be standardised.
    public var code: String
    /// The name of the template sheet the drawing came from.
    public var sheet: String
    public var added: Date

    public init(id: UUID = UUID(), code: SolidCode, sheet: String, added: Date = Date()) {
        self.id = id
        self.code = code.description
        self.sheet = sheet
        self.added = added
    }
}

/// A set of drawn tiles that share a port count.
public struct MonsterLibrary: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var name: String
    public var portsPerEdge: Int
    public var drawings: [TileDrawing]

    public init(id: UUID = UUID(), name: String, portsPerEdge: Int, drawings: [TileDrawing] = []) {
        self.id = id
        self.name = name
        self.portsPerEdge = portsPerEdge
        self.drawings = drawings
    }

    public func code(of drawing: TileDrawing) -> SolidCode? {
        SolidCode(drawing.code, portsPerEdge: portsPerEdge)
    }

    /// The drawings of one tile: every picture whose code is a turn of the
    /// same tile. A flipped tile is a different tile here, because it has
    /// its own drawings.
    public struct Group: Identifiable, Hashable, Sendable {
        /// The tile in its standard turn.
        public var code: SolidCode
        public var drawings: [TileDrawing]
        public var id: SolidCode { code }
    }

    /// The library's tiles, simplest first, each with its drawings in the
    /// order they were added.
    public var groups: [Group] {
        var byCode: [SolidCode: [TileDrawing]] = [:]
        for drawing in drawings {
            guard let code = code(of: drawing) else { continue }
            byCode[code.turned, default: []].append(drawing)
        }
        return byCode
            .map { Group(code: $0.key, drawings: $0.value.sorted { ($0.added, $0.id.uuidString) < ($1.added, $1.id.uuidString) }) }
            .sorted { lhs, rhs in
                if lhs.code.crossingCount != rhs.code.crossingCount {
                    return lhs.code.crossingCount < rhs.code.crossingCount
                }
                return SolidCode.precedes(lhs.code, rhs.code)
            }
    }
}

extension SolidCode {
    /// The same tile in a standard turn, without flipping it.
    public var turned: SolidCode {
        canonical(under: Self.turns(sides: edgeCount))
    }
}

extension SheetLayout {
    /// The square that holds a tile and its run-over, in page pixels from
    /// the top left. This is the piece cut out of a drawn page.
    public func tileBox(_ index: Int) -> (x: Double, y: Double, side: Double) {
        let side = Double(tileWidth) * (1 + Self.bleed)
        let center = cellCenter(index)
        return (center.x - side / 2, center.y - side / 2, side)
    }
}

extension SheetTemplate {
    /// Which page each of some image files holds, counting pages from 0,
    /// or nil for a file that is no page.
    ///
    /// The last number in each name is its page, as in "Sheet 1 pg3.png".
    /// When that does not give every file a page of its own, the files are
    /// taken in name order instead.
    public static func pages(forFiles names: [String], pageCount: Int) -> [Int?] {
        let numbered = names.map { name -> Int? in
            let stem = (name as NSString).deletingPathExtension
            var digits = ""
            for character in stem.reversed() {
                if character.isNumber {
                    digits.insert(character, at: digits.startIndex)
                } else if !digits.isEmpty {
                    break
                }
            }
            guard let number = Int(digits), (1...max(1, pageCount)).contains(number) else { return nil }
            return number - 1
        }
        if !numbered.contains(nil), Set(numbered).count == names.count {
            return numbered
        }
        let order = names.indices.sorted {
            names[$0].localizedStandardCompare(names[$1]) == .orderedAscending
        }
        var result = [Int?](repeating: nil, count: names.count)
        for (page, index) in order.enumerated() where page < pageCount {
            result[index] = page
        }
        return result
    }
}
