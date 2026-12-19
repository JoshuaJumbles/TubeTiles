import Testing
@testable import TubeKit

/// A goal or an opening with no twin breaks the symmetry where it stands.
/// The rest of the maze should still keep it.
@Suite struct LoneEndpointTests {
    /// The share of tiles that match every one of their images.
    private func symmetricShare(of maze: Maze, under symmetry: Symmetry) -> Double {
        let matching = maze.cells.filter { cell, tile in
            maze.tiling.images(of: cell, under: symmetry).allSatisfy { image in
                maze.cells[image.cell].map { $0.looksLike(tile.transformed(by: image.tile)) } ?? false
            }
        }
        return maze.cells.isEmpty ? 0 : Double(matching.count) / Double(maze.cells.count)
    }

    /// A library to draw from: the tiles of a few made-up mazes, goal
    /// tiles among them.
    private func library(for symmetry: Symmetry, goals: [HexCoord]) -> [Tile] {
        var tiles: [Tile.ID: Tile] = [:]
        for seed: UInt64 in 100..<106 {
            var random = SeededGenerator(seed: seed)
            var maze = Maze(portsPerEdge: 2, radius: 3)
            maze.setGoals(goals)
            MazeGenerator(tiles: []).fill(&maze, symmetry: seed % 2 == 0 ? symmetry : .none, using: &random)
            for placed in maze.cells.values { tiles[placed.source.id] = placed.source }
        }
        return tiles.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    @Test(arguments: [Symmetry.half, .mirror])
    func goalsWithoutTwinsLeaveMostOfTheMazeSymmetric(symmetry: Symmetry) {
        // Neither goal is the other's image under a half turn or a mirror.
        let goals = [HexCoord(q: 2, r: -1), HexCoord(q: -1, r: 3)]
        let generator = MazeGenerator(tiles: library(for: symmetry, goals: goals), synthesis: nil)
        var total = 0.0
        let seeds: Range<UInt64> = 0..<8
        for seed in seeds {
            var random = SeededGenerator(seed: seed)
            var maze = Maze(portsPerEdge: 2, radius: 3)
            maze.setGoals(goals)
            generator.fill(&maze, symmetry: symmetry, maxSteps: 400, using: &random)
            total += symmetricShare(of: maze, under: symmetry)
        }
        // Before, about one cell in twenty kept the symmetry.
        #expect(total / Double(seeds.count) > 0.4)
    }
}
