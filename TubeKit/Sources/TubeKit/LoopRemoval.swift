/// Taking whole loops out of a maze.
///
/// A loop uses both sides of every edge it crosses, so lifting it out leaves
/// nothing hanging: what is left of each tile still meets its neighbours, and
/// every other path runs as it did.
extension Maze {
    /// The closed loop through `ref`, followed by its images under
    /// `symmetry`. An image is left out where the maze has no loop running
    /// exactly there. Empty if the path through `ref` is not a closed loop.
    public func loops(through ref: PortRef, symmetry: Symmetry = .none, in paths: MazePaths) -> [MazePath] {
        guard let index = paths.index(of: ref), paths.paths[index].isClosed else { return [] }
        let refs = paths.paths[index].portRefs
        var images = Array(repeating: Set<PortRef>(), count: tiling.images(of: ref.coord, under: symmetry).count)
        for ref in refs {
            for (number, image) in tiling.images(of: ref.coord, under: symmetry).enumerated() {
                images[number].insert(PortRef(
                    coord: image.cell, port: image.tile.apply(to: ref.port, portsPerEdge: portsPerEdge)
                ))
            }
        }
        var found = [index]
        for image in images {
            guard let any = image.first, let match = paths.index(of: any), !found.contains(match),
                  paths.paths[match].isClosed, paths.paths[match].portRefs == image
            else { continue }
            found.append(match)
        }
        return found.map { paths.paths[$0] }
    }

    /// The maze without the given loops.
    ///
    /// What is left of a tile is swapped for one of `tiles` that draws the
    /// same pipes, if there is one. Otherwise it stays as a made-up tile. A
    /// cell left with no pipes is emptied.
    public func removing(_ loops: [MazePath], tiles: [Tile] = []) -> Maze {
        var gone: [HexCoord: Set<Port>] = [:]
        for step in loops.filter(\.isClosed).flatMap(\.steps) {
            gone[step.coord, default: []].formUnion(step.pipe.ports)
        }

        var left: [(coord: HexCoord, tile: PlacedTile)] = []
        for coord in gone.keys.sorted() {
            guard let placed = cells[coord], let ports = gone[coord] else { continue }
            // The oriented tile lists its pipes in the order the source does.
            let pipes = zip(placed.source.pipes, placed.oriented.pipes).filter { !ports.contains($1.a) }.map(\.0)
            guard !pipes.isEmpty else { continue }
            left.append((coord, PlacedTile(
                Tile(
                    portsPerEdge: portsPerEdge, gauge: placed.source.gauge, shape: placed.source.shape,
                    uncheckedPipes: pipes
                ),
                transform: placed.transform, isGenerated: true
            )))
        }

        var next = self
        for coord in gone.keys { next.remove(at: coord) }
        let known = TileFinder(tiles: tiles, pipeCounts: Set(left.map { $0.tile.source.pipes.count }))
        // Equal leftovers share one made-up tile, as copies of it.
        var made: [Tile] = []
        for (coord, tile) in left {
            var tile = tile
            if let match = known.placement(drawing: tile.oriented) {
                tile = match
            } else if let match = TileFinder(tiles: made).placement(drawing: tile.oriented) {
                tile = PlacedTile(match.source, transform: match.transform, isGenerated: true)
            } else {
                made.append(tile.source)
            }
            // Always fits: the pipes left are ones that were there before.
            next = next.placing(tile, at: coord) ?? next
        }
        return next
    }
}

/// Finds which of a set of tiles draws given pipes, once turned or flipped.
private struct TileFinder {
    /// What turning and flipping a tile leaves the same, and is quick to
    /// work out: enough to rule out nearly every tile of a large library.
    private struct Trait: Hashable {
        var shape: TileShape
        var gauge: PipeGauge
        var kinds: [String]
        var portsOnEdges: [Int]

        init(_ tile: Tile) {
            shape = tile.shape
            gauge = tile.gauge
            kinds = tile.pipes.map(\.kind.rawValue).sorted()
            var counts = Array(repeating: 0, count: tile.shape.edgeCount)
            for port in tile.occupiedPorts { counts[port.edge] += 1 }
            portsOnEdges = counts.sorted()
        }
    }

    private var tiles: [Trait: [Tile]]

    init(tiles: [Tile], pipeCounts: Set<Int>? = nil) {
        self.tiles = Dictionary(
            grouping: tiles.filter { pipeCounts?.contains($0.pipes.count) ?? true }, by: Trait.init
        )
    }

    func placement(drawing wanted: Tile) -> PlacedTile? {
        func lines(_ tile: Tile) -> Set<Line> { Set(tile.pipes.map(Line.init)) }
        let target = lines(wanted)
        for tile in tiles[Trait(wanted)] ?? [] where tile.portsPerEdge == wanted.portsPerEdge {
            for transform in tile.shape.transforms where lines(tile.transformed(by: transform)) == target {
                return PlacedTile(tile, transform: transform)
            }
        }
        return nil
    }

    /// A pipe without regard to which end comes first.
    private struct Line: Hashable {
        var kind: PipeKind
        var ends: Set<Port>

        init(_ pipe: Pipe) {
            kind = pipe.kind
            ends = Set(pipe.ports)
        }
    }
}
