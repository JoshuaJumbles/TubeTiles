import Testing
@testable import TubeKit

/// Taking a loop out of a finished maze.
@Suite struct LoopRemovalTests {
    private func grown(
        seed: UInt64, symmetry: Symmetry = .none, tiling: Tiling = .hexagonal, mask: Mask? = nil, goals: [HexCoord] = []
    ) -> Maze? {
        var random = SeededGenerator(seed: seed)
        var maze = Maze(portsPerEdge: 4, radius: 2, mask: mask, tiling: tiling)
        maze.setGoals(goals)
        let generator = MazeGenerator(tiles: [], synthesis: .init(growth: 0.6))
        return generator.fill(&maze, symmetry: symmetry, using: &random) ? maze : nil
    }

    private func ref(_ path: MazePath) -> PortRef {
        PortRef(coord: path.steps[0].coord, port: path.steps[0].pipe.a)
    }

    private func pathSets(_ maze: Maze) -> Set<Set<PortRef>> { Set(maze.paths.paths.map(\.portRefs)) }

    private func checkRemovals(from maze: Maze) -> Int {
        let paths = maze.paths
        let before = pathSets(maze)
        var checked = 0
        for path in paths.paths where path.isClosed {
            let next = maze.removing(maze.loops(through: ref(path), in: paths))
            #expect(next.openCells.isEmpty)
            #expect(pathSets(next) == before.subtracting([path.portRefs]))
            for (coord, placed) in next.cells {
                #expect(!placed.oriented.pipes.isEmpty)
                #expect(next.fits(placed.code, at: coord))
                // Nothing is drawn that was not there before.
                #expect(Set(placed.oriented.pipes).isSubset(of: maze.cells[coord]?.oriented.pipes ?? []))
            }
            checked += 1
        }
        return checked
    }

    @Test(arguments: [Tiling.hexagonal, .square, .cairo, .truncatedSquare, .trihexagonal])
    func onlyTheChosenLoopGoes(tiling: Tiling) {
        let checked = (0..<6).compactMap { grown(seed: $0, tiling: tiling) }.map(checkRemovals).reduce(0, +)
        #expect(checked > 10)
    }

    @Test func boundsAreKept() {
        let mask = Mask.rectangle(width: 7, height: 6)
        let checked = (0..<6).compactMap { grown(seed: $0, mask: mask) }.map(checkRemovals).reduce(0, +)
        #expect(checked > 5)
    }

    @Test(arguments: [Symmetry.mirror, .half, .third, .sixth])
    func imagesGoTogetherAndTheMazeStaysSymmetric(symmetry: Symmetry) {
        var grouped = 0
        for seed in UInt64(0)..<6 {
            guard let maze = grown(seed: seed, symmetry: symmetry) else { continue }
            let paths = maze.paths
            for path in paths.paths where path.isClosed {
                let loops = maze.loops(through: ref(path), symmetry: symmetry, in: paths)
                #expect(loops.first?.portRefs == path.portRefs)
                #expect(Set(loops.map(\.portRefs)).count == loops.count)
                let next = maze.removing(loops)
                #expect(next.paths.paths.count == paths.paths.count - loops.count)
                if loops.count > 1 { grouped += 1 }
                // Each cell still looks like its images.
                for (coord, placed) in next.cells {
                    for image in next.tiling.images(of: coord, under: symmetry) {
                        #expect(next.cells[image.cell]?.code == placed.transformed(by: image.tile).code)
                    }
                }
            }
        }
        #expect(grouped > 0)
    }

    @Test func withoutAMatchOnlyTheChosenLoopGoes() throws {
        // Grown with no symmetry, so images rarely land on a loop.
        let maze = try #require(grown(seed: 1))
        let paths = maze.paths
        let path = try #require(paths.paths.first { $0.isClosed && $0.steps.count > 8 })
        let loops = maze.loops(through: ref(path), symmetry: .sixth, in: paths)
        #expect(loops.map(\.portRefs) == [path.portRefs])
    }

    @Test func aPathBetweenGoalsIsNotALoop() throws {
        let goals = [HexCoord(q: 0, r: 0), HexCoord(q: 1, r: 0)]
        let maze = try #require((0..<10).lazy.compactMap { self.grown(seed: $0, goals: goals) }.first)
        let paths = maze.paths
        let open = try #require(paths.paths.first { !$0.isClosed })
        #expect(maze.loops(through: ref(open), in: paths).isEmpty)
        #expect(maze.removing([open]) == maze)
    }

    @Test func aLibraryTileIsUsedWhereOneMatches() throws {
        let maze = try #require(grown(seed: 2))
        let paths = maze.paths
        var swapped = 0
        for path in paths.paths where path.isClosed {
            let loop = maze.loops(through: ref(path), in: paths)
            let plain = maze.removing(loop)
            let touched = Set(path.steps.map(\.coord)).filter { plain.cells[$0] != nil }
            #expect(touched.allSatisfy { plain.cells[$0]?.isGenerated == true })
            // A library holding each leftover, turned and flipped.
            let tiles = touched.compactMap { coord in
                plain.cells[coord].map { placed in
                    Tile(portsPerEdge: 4, uncheckedPipes: placed.oriented.transformed(by: TileTransform(turns: 2, mirrored: true)).pipes.reversed())
                }
            }
            let next = maze.removing(loop, tiles: tiles)
            #expect(pathSets(next) == pathSets(plain))
            for coord in touched {
                let placed = try #require(next.cells[coord])
                #expect(!placed.isGenerated)
                #expect(tiles.contains { $0.id == placed.source.id })
                swapped += 1
            }
        }
        #expect(swapped > 0)
    }
}
