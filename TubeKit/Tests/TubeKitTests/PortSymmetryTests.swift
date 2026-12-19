import Testing
@testable import TubeKit

/// Keeping a symmetric maze's ports the same where a cell maps onto
/// itself, without asking the same of its pipes.
@Suite struct PortSymmetryTests {
    /// Every port in use, joined edge to edge in three groups. The ports
    /// look the same after a sixth of a turn. The pipes only do after a
    /// third.
    private func pairs() throws -> Tile {
        var tile = Tile(portsPerEdge: 2)
        for edge in [0, 2, 4] {
            try tile.add(Pipe(.bezier, a: Port(edge: edge, slot: 1), b: Port(edge: edge + 1, slot: 0)))
            try tile.add(Pipe(.bezier, a: Port(edge: edge, slot: 0), b: Port(edge: edge + 1, slot: 1)))
        }
        return tile
    }

    @Test func aTileWithMatchingPortsGoesInTheMiddle() throws {
        let tile = PlacedTile(try pairs())
        let maze = Maze(portsPerEdge: 2, radius: 2)
        #expect(maze.placing(tile, at: .origin, symmetry: .third) != nil)
        #expect(maze.placing(tile, at: .origin, symmetry: .sixth) == nil)
        #expect(maze.placing(tile, at: .origin, symmetry: .sixth, matching: .ports) != nil)
        // Away from the middle nothing changes: the tile and its images
        // are copies of each other either way.
        let off = HexCoord(q: 1, r: 0)
        let byPaths = maze.placing(tile, at: off, symmetry: .sixth)
        #expect(byPaths != nil)
        #expect(byPaths == maze.placing(tile, at: off, symmetry: .sixth, matching: .ports))
    }

    @Test func portsStillHaveToMatch() throws {
        // Ports on two edges only: nothing a sixth of a turn leaves alone.
        var tile = Tile(portsPerEdge: 2)
        try tile.add(Pipe(.bezier, a: Port(edge: 0, slot: 0), b: Port(edge: 1, slot: 0)))
        let maze = Maze(portsPerEdge: 2, radius: 2)
        #expect(maze.placing(PlacedTile(tile), at: .origin, symmetry: .sixth, matching: .ports) == nil)
    }

    @Test func theGeneratorUsesSuchATileAndTurnsItByChance() throws {
        let tiles = [try pairs()]
        let maze = Maze(portsPerEdge: 2, radius: 2)
        var random = SeededGenerator(seed: 4)
        // Matching paths, the library tile cannot go in the middle, so
        // whatever does is made up.
        let strict = MazeGenerator(tiles: tiles)
        for _ in 0..<10 {
            if let next = strict.placingRandomTile(in: maze, at: .origin, symmetry: .sixth, using: &random) {
                #expect(next.cells[.origin]?.isGenerated == true)
            }
        }

        let loose = MazeGenerator(tiles: tiles, matching: .ports)
        var seen: Set<Set<Pipe>> = []
        for _ in 0..<20 {
            let next = try #require(loose.placingRandomTile(in: maze, at: .origin, symmetry: .sixth, using: &random))
            let placed = try #require(next.cells[.origin])
            #expect(!placed.isGenerated)
            seen.insert(Set(placed.oriented.pipes))
        }
        // The tile looks more than one way, and more than one turns up.
        #expect(seen.count > 1)
    }

    @Test(arguments: [Symmetry.mirror, .half, .sixth])
    func aMazeGrownThisWayKeepsItsPortsSymmetric(symmetry: Symmetry) {
        for seed: UInt64 in 0..<4 {
            var random = SeededGenerator(seed: seed)
            var maze = Maze(portsPerEdge: 3, radius: 3)
            MazeGenerator(tiles: [], matching: .ports).fill(&maze, symmetry: symmetry, using: &random)
            for (cell, tile) in maze.cells {
                for image in maze.tiling.images(of: cell, under: symmetry) {
                    #expect(maze.cells[image.cell]?.code == tile.transformed(by: image.tile).code)
                }
            }
        }
    }
}

/// Merge loops follows the same choice as the generator.
@Suite struct PortSymmetryMergeTests {
    /// A middle tile that turns every pair of pipes straight back out, in
    /// a ring of tiles that turn them straight back in: six small loops,
    /// the same after a sixth of a turn.
    private func sixLoops() throws -> (maze: Maze, tiles: [Tile]) {
        var maze = Maze(portsPerEdge: 4, radius: 1)
        var middle = Tile(portsPerEdge: 4)
        for edge in 0..<6 {
            try middle.add(Pipe(.bezier, a: Port(edge: edge, slot: 0), b: Port(edge: edge, slot: 3)))
        }
        maze = try #require(maze.placing(PlacedTile(middle), at: .origin, symmetry: .sixth))
        let (cell, facing) = maze.tiling.neighbour(of: .origin, across: 0)
        var outer = Tile(portsPerEdge: 4)
        try outer.add(Pipe(.bezier, a: Port(edge: facing, slot: 0), b: Port(edge: facing, slot: 3)))
        maze = try #require(maze.placing(PlacedTile(outer), at: cell, symmetry: .sixth))
        #expect(maze.isSealed)
        #expect(maze.paths.paths.count == 6)

        // The only other tile on the same ports joins the edges in pairs,
        // which a third of a turn leaves alone and a sixth does not.
        var joined = Tile(portsPerEdge: 4)
        for edge in [0, 2, 4] {
            try joined.add(Pipe(.bezier, a: Port(edge: edge, slot: 3), b: Port(edge: edge + 1, slot: 0)))
            try joined.add(Pipe(.bezier, a: Port(edge: edge, slot: 0), b: Port(edge: edge + 1, slot: 3)))
        }
        return (maze, [middle, outer, joined])
    }

    @Test func matchingPathsTheMiddleCannotTakeALopsidedTile() throws {
        var (maze, tiles) = try sixLoops()
        var random = SeededGenerator(seed: 1)
        let merger = LoopMerger(generator: MazeGenerator(tiles: tiles, synthesis: nil))
        #expect(!merger.mergeStep(&maze, symmetry: .sixth, using: &random))
        #expect(maze.paths.paths.count == 6)
    }

    @Test func matchingPortsItCan() throws {
        var (maze, tiles) = try sixLoops()
        var random = SeededGenerator(seed: 1)
        let merger = LoopMerger(generator: MazeGenerator(tiles: tiles, synthesis: nil, matching: .ports))
        #expect(merger.mergeStep(&maze, symmetry: .sixth, using: &random))
        #expect(maze.paths.paths.count == 3)
        #expect(maze.cells[.origin]?.source.id == tiles[2].id)
    }

    @Test func matchingPortsTwoPipesInTheMiddleMaySwapPartners() throws {
        // No library tile to swap in, so the merger has to rewire.
        var (maze, tiles) = try sixLoops()
        var random = SeededGenerator(seed: 1)
        let merger = LoopMerger(generator: MazeGenerator(tiles: Array(tiles.prefix(2)), matching: .ports))
        let merges = merger.mergeAll(&maze, symmetry: .sixth, using: &random)
        #expect(merges > 0)
        #expect(maze.paths.paths.count == 1)
        // The ports have not moved, so the ring still fits.
        #expect(maze.isSealed)
        for (cell, tile) in maze.cells {
            for image in maze.tiling.images(of: cell, under: .sixth) {
                #expect(maze.cells[image.cell]?.code == tile.transformed(by: image.tile).code)
            }
        }
    }
}
