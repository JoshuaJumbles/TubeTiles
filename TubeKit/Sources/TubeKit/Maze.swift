import Foundation

/// A library tile in a particular placement.
public struct PlacedTile: Hashable, Sendable, Codable {
    public let source: Tile
    public let transform: TileTransform
    /// The tile as it sits on the grid.
    public let oriented: Tile
    /// The edge code of `oriented`, kept because it is read constantly.
    public let code: EdgeCode
    /// True for a tile made up by the generator rather than taken from the
    /// library.
    public let isGenerated: Bool

    public init(_ source: Tile, transform: TileTransform = .identity, isGenerated: Bool = false) {
        self.source = source
        // A placement turns through the tile's own number of sides, so one
        // given for another shape (the plain "as it is" above all) is read
        // as the same turns of this one.
        let sides = source.shape.edgeCount
        let transform = transform.sides == sides
            ? transform
            : TileTransform(turns: transform.turns, mirrored: transform.mirrored, sides: sides)
        self.transform = transform
        self.isGenerated = isGenerated
        oriented = source.transformed(by: transform)
        code = oriented.edgeCode
    }

    /// This placement after the whole grid is flipped and turned.
    public func transformed(by gridTransform: TileTransform) -> PlacedTile {
        PlacedTile(source, transform: transform.then(gridTransform), isGenerated: isGenerated)
    }

    /// Whether two placements put the same pipes on the grid.
    public func looksLike(_ other: PlacedTile) -> Bool {
        Set(oriented.pipes) == Set(other.oriented.pipes)
    }

    // Only the source tile and how it is placed are stored. The oriented
    // tile and its edge code are worked out again on loading, so a file
    // cannot hold a placement that disagrees with itself.
    private enum CodingKeys: String, CodingKey {
        case source, transform, isGenerated
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            try container.decode(Tile.self, forKey: .source),
            transform: try container.decode(TileTransform.self, forKey: .transform),
            isGenerated: try container.decodeIfPresent(Bool.self, forKey: .isGenerated) ?? false
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(transform, forKey: .transform)
        try container.encode(isGenerated, forKey: .isGenerated)
    }
}

/// Tiles laid out on a region of the hex grid.
///
/// Without a mask, the region is every cell within `radius` rings of the
/// origin. Its outline is sealed: no pipe may point out of it, except
/// through an opening. Inside, a cell may be empty, and an empty cell is
/// fine as long as no neighbouring pipe points into it.
///
/// With a mask, the region is whatever part of that hexagon the mask covers.
/// Ports outside the mask are closed, cells left without ports are out of
/// play, and a pipe whose drawn shape would cross the mask is refused. A
/// masked maze has no openings.
public struct Maze: Hashable, Sendable, Codable {
    public let portsPerEdge: Int
    public let radius: Int
    /// How the cells are laid out.
    public let tiling: Tiling
    /// How thick the maze's pipes are drawn. Every tile in it is drawn at
    /// this thickness, whatever it was made at.
    public let gauge: PipeGauge
    /// The space the maze may take up, or nil for the whole hexagon.
    public let mask: Mask?
    /// How the mask falls on the grid. Follows from the three above.
    private let region: MaskedRegion?
    public private(set) var cells: [HexCoord: PlacedTile] = [:]
    /// Ports on the outline where a pipe is required to leave the region:
    /// the entrance and exit of an open path.
    public private(set) var openings: Set<PortRef> = []
    /// Cells whose tile must contain a dead end: where a path starts or
    /// finishes inside the maze.
    public private(set) var goals: Set<HexCoord> = []

    /// How many path ends the maze asks for. Every path has two ends or
    /// none, so a maze can only be finished when this is even.
    public var endCount: Int { openings.count + goals.count }

    public init(
        portsPerEdge: Int, radius: Int, mask: Mask? = nil, gauge: PipeGauge = .standard,
        tiling: Tiling = .hexagonal
    ) {
        self.portsPerEdge = portsPerEdge
        self.radius = radius
        self.tiling = tiling
        self.mask = mask
        self.gauge = gauge
        region = mask.map {
            MaskedRegionCache.shared.region(for: .init(
                mask: $0, portsPerEdge: portsPerEdge, gauge: gauge, tiling: tiling, radius: radius
            ))
        }
    }

    /// The sizes the pipes in a cell are drawn and checked at.
    public func style(at coord: HexCoord) -> TileStyle {
        TileStyle(portsPerEdge: portsPerEdge, gauge: gauge, shape: tiling.shape(of: coord))
    }

    /// The sizes the maze's pipes are drawn at. Pipe widths are the same in
    /// every cell, whatever its shape, and widths are all this is for: the
    /// line a pipe follows depends on its cell's shape, so drawing one
    /// needs `style(at:)`.
    public var style: TileStyle { style(at: .origin) }

    /// The edges of a cell, by number.
    public func edges(at coord: HexCoord) -> Range<Int> {
        0..<tiling.shape(of: coord).edgeCount
    }

    /// Where a cell sits in the plane and how it is turned.
    public func frame(of coord: HexCoord) -> CellFrame {
        tiling.frame(of: coord)
    }

    /// Centre of a cell, in units of a tile's edge.
    public func center(of coord: HexCoord) -> Point {
        tiling.center(of: coord)
    }

    /// Enough rings to hold everything `mask` covers, up to `limit`.
    public static func radius(covering mask: Mask, limit: Int, tiling: Tiling = .hexagonal) -> Int {
        guard let bounds = mask.bounds else { return 1 }
        return tiling.radius(covering: bounds, limit: limit)
    }

    /// The same tiles on a region of a different shape. A tile stays if its
    /// cell is still in play and it keeps to the new shape; the rest are
    /// dropped, as are openings when the new shape has a mask.
    public func reshaped(radius: Int, mask: Mask?) -> Maze {
        rebuilt(radius: radius, mask: mask, gauge: gauge)
    }

    /// The same maze with thicker or thinner pipes. Thicker pipes need more
    /// room, so tiles at the edge of a mask may no longer keep inside it;
    /// those are dropped.
    public func regauged(_ gauge: PipeGauge) -> Maze {
        rebuilt(radius: radius, mask: mask, gauge: gauge)
    }

    private func rebuilt(radius: Int, mask: Mask?, gauge: PipeGauge) -> Maze {
        var next = Maze(portsPerEdge: portsPerEdge, radius: radius, mask: mask, gauge: gauge, tiling: tiling)
        next.goals = goals.filter(next.contains)
        next.openings = openings.filter(next.isOnOutline)
        for (coord, old) in cells where next.contains(coord) {
            let placed = old.source.gauge == gauge
                ? old
                : PlacedTile(old.source.gauged(gauge), transform: old.transform, isGenerated: old.isGenerated)
            if next.staysInside(placed, at: coord) { next.cells[coord] = placed }
        }
        for coord in next.cells.keys.sorted() {
            if let placed = next.cells[coord], !next.fits(placed.code, at: coord) {
                next.cells[coord] = nil
            }
        }
        return next
    }

    // Stored as a plain list of cells, in a stable order. Anything in a file
    // that could not be part of this maze (a cell outside the region, a tile
    // with the wrong port count, an opening off the outline) is dropped.
    private enum CodingKeys: String, CodingKey {
        case portsPerEdge, radius, tiling, mask, gauge, cells, openings, goals
    }

    private struct StoredCell: Codable {
        var coord: HexCoord
        var tile: PlacedTile
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            portsPerEdge: try container.decode(Int.self, forKey: .portsPerEdge),
            radius: try container.decode(Int.self, forKey: .radius),
            mask: try container.decodeIfPresent(Mask.self, forKey: .mask),
            gauge: try container.decodeIfPresent(PipeGauge.self, forKey: .gauge) ?? .standard,
            tiling: try container.decodeIfPresent(Tiling.self, forKey: .tiling) ?? .hexagonal
        )
        for cell in try container.decode([StoredCell].self, forKey: .cells)
        where contains(cell.coord) && cell.tile.source.portsPerEdge == portsPerEdge
            && staysInside(cell.tile, at: cell.coord) {
            cells[cell.coord] = cell.tile
        }
        let stored = try container.decodeIfPresent([PortRef].self, forKey: .openings) ?? []
        openings = Set(stored.filter(isOnOutline))
        goals = Set((try container.decodeIfPresent([HexCoord].self, forKey: .goals) ?? []).filter(contains))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(portsPerEdge, forKey: .portsPerEdge)
        try container.encode(radius, forKey: .radius)
        if tiling != .hexagonal { try container.encode(tiling, forKey: .tiling) }
        try container.encodeIfPresent(mask, forKey: .mask)
        if gauge != .standard { try container.encode(gauge, forKey: .gauge) }
        let stored = cells.keys.sorted().compactMap { coord in
            cells[coord].map { StoredCell(coord: coord, tile: $0) }
        }
        try container.encode(stored, forKey: .cells)
        try container.encode(openings.sorted { ($0.coord, $0.port) < ($1.coord, $1.port) }, forKey: .openings)
        try container.encode(goals.sorted(), forKey: .goals)
    }

    public func contains(_ coord: HexCoord) -> Bool {
        tiling.isCell(coord) && tiling.ring(of: coord) <= radius && (region?.active.contains(coord) ?? true)
    }

    // MARK: Mask

    /// The ports on `edge` of `coord` that the mask leaves usable, as bits
    /// in edge-code order. Every port, where there is no mask.
    public func allowedValue(at coord: HexCoord, edge: Int) -> Int {
        region?.allowed[coord]?[edge] ?? (1 << portsPerEdge) - 1
    }

    /// The ports of `coord` that the mask closes.
    public func closedPorts(at coord: HexCoord) -> Set<Port> {
        guard let edges = region?.allowed[coord] else { return [] }
        var closed: Set<Port> = []
        for (edge, value) in edges.enumerated() {
            for slot in 0..<portsPerEdge where value & (1 << (portsPerEdge - 1 - slot)) == 0 {
                closed.insert(Port(edge: edge, slot: slot))
            }
        }
        return closed
    }

    /// Whether a pipe at `coord` could reach outside the mask, so that its
    /// shape has to be checked.
    public func isOnBorder(_ coord: HexCoord) -> Bool {
        region?.border.contains(coord) ?? false
    }

    /// Whether `pipe`, drawn in the cell at `coord`, keeps its whole width
    /// inside the mask.
    public func staysInside(_ pipe: Pipe, at coord: HexCoord) -> Bool {
        guard let mask, isOnBorder(coord) else { return true }
        return MaskedRegion.staysInside(pipe, in: frame(of: coord), mask: mask, style: style(at: coord))
    }

    /// Whether every pipe of `tile`, placed at `coord`, stays inside the
    /// mask and off the ports it closes.
    public func staysInside(_ tile: PlacedTile, at coord: HexCoord) -> Bool {
        guard isOnBorder(coord) else { return true }
        for edge in edges(at: coord) where tile.code.values[edge] & ~allowedValue(at: coord, edge: edge) != 0 {
            return false
        }
        return tile.oriented.pipes.allSatisfy { staysInside($0, at: coord) }
    }

    // MARK: Cells

    /// Every cell of the region, in a stable order.
    public var coords: [HexCoord] {
        tiling.cells(radius: radius).filter(contains)
    }

    public var cellCount: Int { region?.active.count ?? tiling.cellCount(radius: radius) }

    /// Whether `ref` is a port on the outline, facing out of the region.
    /// A masked region has no such ports: its edge runs wherever the mask
    /// does, not along the sides of cells.
    public func isOnOutline(_ ref: PortRef) -> Bool {
        mask == nil && contains(ref.coord)
            && tiling.shape(of: ref.coord).isValid(ref.port, portsPerEdge: portsPerEdge)
            && !contains(tiling.neighbour(of: ref.coord, across: ref.port.edge).cell)
    }

    /// Every port on the outline, going round the region.
    public var outlinePorts: [PortRef] {
        coords.flatMap { coord in
            edges(at: coord).flatMap { edge in
                (0..<portsPerEdge).map { PortRef(coord: coord, port: Port(edge: edge, slot: $0)) }
            }
        }.filter(isOnOutline)
    }

    /// Replaces the openings. Ports that are not on the outline are ignored.
    /// A tile that no longer fits its cell, because an opening beside it was
    /// added or removed, is taken out so the cell can be regrown.
    public mutating func setOpenings(_ refs: some Sequence<PortRef>) {
        let next = Set(refs.filter(isOnOutline))
        let touched = Set(openings.symmetricDifference(next).map(\.coord))
        openings = next
        for coord in touched {
            if let placed = cells[coord], !fits(placed.code, at: coord) {
                cells[coord] = nil
            }
        }
    }

    /// Replaces the goals. Cells outside the region are ignored. The tile at
    /// any cell that becomes or stops being a goal is taken out, since it
    /// needs a different kind of tile.
    public mutating func setGoals(_ coords: some Sequence<HexCoord>) {
        let next = Set(coords.filter(contains))
        for coord in goals.symmetricDifference(next) {
            cells[coord] = nil
        }
        goals = next
    }

    /// The value a tile at `coord` must show on `edge`, or nil if anything
    /// goes: on the outline, exactly the openings there (usually none), and
    /// otherwise whatever a placed neighbour needs.
    public func requirement(at coord: HexCoord, edge: Int) -> Int? {
        let (neighbour, facing) = tiling.neighbour(of: coord, across: edge)
        guard contains(neighbour) else {
            var value = 0
            for opening in openings where opening.coord == coord && opening.port.edge == edge {
                value |= 1 << (portsPerEdge - 1 - opening.port.slot)
            }
            return value
        }
        guard let placed = cells[neighbour] else { return nil }
        return placed.code.requiredNeighbourValue(forEdge: facing)
    }

    /// Whether an edge code satisfies every requirement at `coord`, and
    /// uses no port the mask closes.
    public func fits(_ code: EdgeCode, at coord: HexCoord) -> Bool {
        guard code.values.count == edges(at: coord).count else { return false }
        for edge in edges(at: coord) {
            if let required = requirement(at: coord, edge: edge), required != code.values[edge] {
                return false
            }
            if code.values[edge] & ~allowedValue(at: coord, edge: edge) != 0 {
                return false
            }
        }
        return true
    }

    /// Empty cells that must still be filled: ones a neighbouring pipe or an
    /// opening points into, and goals. The maze is not finished until there
    /// are none.
    public var openCells: [HexCoord] {
        coords.filter { coord in
            guard cells[coord] == nil else { return false }
            return goals.contains(coord) || edges(at: coord).contains { edge in
                (requirement(at: coord, edge: edge) ?? 0) != 0
            }
        }
    }

    /// Whether any of the given cells is in a pocket of empty cells that
    /// can never be filled.
    ///
    /// Every pipe has two ends, so a tile uses an even number of ports, or
    /// an odd number if it ends one pipe in a room for a goal. Add that up
    /// over a group of empty cells joined to each other: the pipes pointing
    /// into the group from the tiles round it, plus its entrances and goals,
    /// have to come to an even number. If they come to an odd one, no choice
    /// of tiles fills the group, and taking tiles out round it does not
    /// help, because each tile taken out brings an even number with it.
    ///
    /// A maze kept symmetric by turning has a stricter rule for a group
    /// that the turn maps onto itself, such as an empty band right round
    /// the centre. It is filled the same way in each of its matching parts,
    /// and the pipes that cross from one part to the next come in matching
    /// pairs, so each part on its own needs an even number from outside.
    public func hasUnfillablePocket(around seeds: some Sequence<HexCoord>, symmetry: Symmetry = .none) -> Bool {
        // Only turns, and only groups clear of a cell the turn maps onto
        // itself: that cell's tile joins the parts in ways of its own.
        let turns = symmetry != .none && symmetry != .mirror
        let centre: HexCoord? = turns && !tiling.stabilizer(of: .origin, symmetry: symmetry).isEmpty ? .origin : nil
        var seen: Set<HexCoord> = []
        for seed in seeds where contains(seed) && cells[seed] == nil && !seen.contains(seed) {
            var ends = 0
            var frontier = [seed]
            var group: Set<HexCoord> = [seed]
            seen.insert(seed)
            while let cell = frontier.popLast() {
                group.insert(cell)
                if goals.contains(cell) { ends += 1 }
                for edge in edges(at: cell) {
                    if let required = requirement(at: cell, edge: edge) {
                        ends += required.nonzeroBitCount
                        continue
                    }
                    // An empty neighbour is part of the pocket if a pipe
                    // could pass between the two.
                    guard allowedValue(at: cell, edge: edge) != 0 else { continue }
                    let next = tiling.neighbour(of: cell, across: edge).cell
                    if seen.insert(next).inserted { frontier.append(next) }
                }
            }
            if ends % 2 != 0 { return true }
            guard turns, centre.map({ !group.contains($0) }) ?? true else { continue }
            // How many ways the turn maps the group onto itself.
            let parts = images(of: seed, symmetry: symmetry).filter(group.contains).count
            if parts > 1, ends % parts == 0, (ends / parts) % 2 != 0 { return true }
        }
        return false
    }

    /// True once there is at least one tile and no pipe is left hanging.
    public var isSealed: Bool {
        !cells.isEmpty && openCells.isEmpty
    }

    /// The maze with `tile` placed at `coord` and at each of its images under
    /// `symmetry`, or nil if any of those cells is taken, the images disagree
    /// with each other, a neighbour does not match, or a pipe would cross
    /// the mask.
    public func placing(
        _ tile: PlacedTile, at coord: HexCoord, symmetry: Symmetry = .none, matching match: SymmetryMatch = .paths
    ) -> Maze? {
        guard tile.source.portsPerEdge == portsPerEdge else { return nil }
        var next = self
        var targets: [HexCoord] = []
        for (target, turn) in tiling.images(of: coord, under: symmetry) {
            let image = tile.transformed(by: turn)
            guard contains(target), cells[target] == nil else { return nil }
            if let earlier = next.cells[target] {
                // A cell that maps onto itself needs a tile that does too:
                // pipe for pipe, or at least port for port.
                guard match == .ports ? earlier.code == image.code : earlier.looksLike(image) else { return nil }
            } else {
                next.cells[target] = image
                targets.append(target)
            }
        }
        for target in targets {
            guard let placed = next.cells[target], next.fits(placed.code, at: target),
                  next.staysInside(placed, at: target)
            else { return nil }
        }
        return next
    }

    /// The cells `placing` would fill for a tile at `coord`.
    public func images(of coord: HexCoord, symmetry: Symmetry) -> [HexCoord] {
        var seen: [HexCoord] = []
        for (target, _) in tiling.images(of: coord, under: symmetry) {
            if !seen.contains(target) { seen.append(target) }
        }
        return seen
    }

    /// Removes the tile at `coord` and at each of its images.
    public mutating func remove(at coord: HexCoord, symmetry: Symmetry = .none) {
        for target in images(of: coord, symmetry: symmetry) {
            cells[target] = nil
        }
    }

    /// Removes every tile. Openings and goals stay where they are.
    public mutating func removeAll() {
        cells.removeAll()
    }
}
