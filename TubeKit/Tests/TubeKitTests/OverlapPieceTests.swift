import Foundation
import Testing
@testable import TubeKit

/// Checks the redrawn pieces at crossings by working out, point by point,
/// which pipe a drawing would show on top.
@Suite struct OverlapPieceTests {
    private func maze(seed: UInt64, symmetry: Symmetry = .none, ports: Int = 4) -> Maze {
        let generator = MazeGenerator(tiles: [], synthesis: .init(growth: 0.6))
        var random = SeededGenerator(seed: seed)
        var maze = Maze(portsPerEdge: ports, radius: 3)
        generator.fill(&maze, symmetry: symmetry, using: &random)
        return maze
    }

    /// How far a point is from a line, and how far along the line the
    /// nearest place is.
    private func nearest(_ line: Polyline, to point: Point) -> (distance: Double, along: Double) {
        var best = (distance: Double.infinity, along: 0.0)
        for index in 1..<line.points.count {
            let start = line.points[index - 1]
            let span = line.points[index] - start
            let length = span.x * span.x + span.y * span.y
            let offset = point - start
            let t = length > 0 ? min(max((offset.x * span.x + offset.y * span.y) / length, 0), 1) : 0
            let distance = point.distance(to: start + span * t)
            if distance < best.distance {
                best = (distance, line.distances[index - 1] + (line.distances[index] - line.distances[index - 1]) * t)
            }
        }
        return best
    }

    struct Tally {
        var checked = 0
        var uncovered = 0
        var wrongPipe = 0
        /// Points where two pipes brush without crossing.
        var grazes = 0
    }

    /// Samples points round every crossing. Wherever the pipes covering a
    /// point have a clear top one, the last piece drawn there must be a
    /// piece of that pipe.
    private func tally(_ maze: Maze) -> Tally {
        let weave = maze.weave()
        var tally = Tally()
        for coord in maze.cells.keys.sorted() {
            let crossings = weave.crossings(at: coord)
            guard !crossings.isEmpty, let placed = maze.cells[coord] else { continue }
            let style = maze.style(at: coord)
            let width = style.pipeWidth
            let pipes = placed.oriented.pipes
            let lines = pipes.map { Polyline(PipeShape($0, style: style)) }
            let margin = width * 0.03

            for crossing in crossings {
                let steps = 12
                for dx in -steps...steps {
                    for dy in -steps...steps {
                        let point = crossing.point + Point(x: Double(dx), y: Double(dy)) * (width * 2 / Double(steps))
                        let near = lines.map { nearest($0, to: point) }
                        let covering = pipes.indices.filter { near[$0].distance < width / 2 - margin }
                        // Leave out points on the fringe of some other pipe.
                        let fringe = pipes.indices.filter { near[$0].distance < width / 2 + margin }
                        guard covering.count >= 2, fringe.count == covering.count else { continue }

                        // The top pipe: over every other pipe here, each
                        // pair crossing exactly once.
                        var top: Int?
                        var clear = true
                        for candidate in covering {
                            var overAll = true
                            for other in covering where other != candidate {
                                let shared = crossings.filter {
                                    ($0.first == pipes[candidate] && $0.second == pipes[other])
                                        || ($0.first == pipes[other] && $0.second == pipes[candidate])
                                }
                                if shared.count != 1 { clear = false }
                                if shared.first?.over != pipes[candidate] { overAll = false }
                            }
                            if overAll { top = candidate }
                        }
                        guard clear, let top else { continue }

                        tally.checked += 1
                        let shown = crossings.last { piece in
                            // A piece is its over pipe along one stretch,
                            // cut to its under pipe along another.
                            guard let over = pipes.firstIndex(of: piece.over), covering.contains(over),
                                  let under = pipes.firstIndex(of: piece.under), covering.contains(under)
                            else { return false }
                            return piece.overRange.contains(near[over].along)
                                && piece.underRange.contains(near[under].along)
                        }
                        if shown == nil {
                            // Two pipes may also brush past each other
                            // away from where they cross. Nothing says
                            // which is on top there, so it is not counted
                            // against the crossing: between the point and
                            // the crossing the pipes come fully apart.
                            let pair = covering.filter { $0 != top }.first.map { (top, $0) }
                            if covering.count == 2, let (over, under) = pair,
                               let crossing = crossings.first(where: { $0.over == pipes[over] && $0.under == pipes[under] }) {
                                let from = near[over].along
                                let apart = (0...400).contains { step in
                                    let along = from + (crossing.overDistance - from) * Double(step) / 400
                                    return lines[under].distance(to: lines[over].point(at: along)) >= width
                                }
                                if apart {
                                    tally.grazes += 1
                                    continue
                                }
                            }
                            tally.uncovered += 1
                        } else if shown?.over != pipes[top] {
                            tally.wrongPipe += 1
                        }
                    }
                }
            }
        }
        return tally
    }

    @Test(arguments: [Symmetry.none, .mirror, .sixth])
    func theUpperPipeIsOnTopWhereverPipesOverlap(symmetry: Symmetry) {
        var total = Tally()
        for seed in 0..<6 as Range<UInt64> {
            let result = tally(maze(seed: seed, symmetry: symmetry))
            total.checked += result.checked
            total.uncovered += result.uncovered
            total.wrongPipe += result.wrongPipe
        }
        #expect(total.checked > 1000)
        #expect(total.uncovered == 0)
        #expect(total.wrongPipe == 0)
    }

    @Test func aPieceCoversAGlancingCrossingFromEndToEnd() throws {
        // Of every pair of curved pipes on a tile, take the pair that
        // crosses at the flattest angle.
        let style = TileStyle(portsPerEdge: 3)
        let ports = TileShape.hexagon.ports(portsPerEdge: 3)
        var flattest: Crossing?
        for a in ports.indices {
            for b in ports.indices where b > a {
                for c in ports.indices where c > a && c != b {
                    for d in ports.indices where d > c && d != b {
                        let tile = Tile(portsPerEdge: 3, uncheckedPipes: [
                            Pipe(.bezier, a: ports[a], b: ports[b]), Pipe(.bezier, a: ports[c], b: ports[d]),
                        ])
                        let found = tile.crossings()
                        guard found.count == 1, let crossing = found.first else { continue }
                        if crossing.sharpness < flattest?.sharpness ?? 1 { flattest = crossing }
                    }
                }
            }
        }
        let crossing = try #require(flattest)
        #expect(crossing.sharpness < 0.3)
        let width = style.pipeWidth
        let first = Polyline(PipeShape(crossing.first, style: style))
        let second = Polyline(PipeShape(crossing.second, style: style))
        #expect(crossing.firstRange.contains(crossing.firstDistance))
        #expect(crossing.secondRange.contains(crossing.secondDistance))
        // Far longer than a square-on crossing needs.
        #expect(crossing.firstRange.upperBound - crossing.firstRange.lowerBound > width * 2.5)
        // At each end of a stretch the pipes are just a pipe's width
        // apart, unless the pipe has run out first.
        for (range, line, other) in [(crossing.firstRange, first, second), (crossing.secondRange, second, first)] {
            for end in [range.lowerBound, range.upperBound] where end > 1e-6 && end < line.length - 1e-6 {
                #expect(abs(other.distance(to: line.point(at: end)) - width) < width * 0.01)
            }
        }
    }

    @Test func aBandIsAsWideAsAStroke() {
        let line = Polyline(points: [Point(x: 0, y: 0), Point(x: 4, y: 0), Point(x: 4, y: 4)])
        let band = line.band(from: 1, to: 6, width: 2)
        #expect(band.count == 2)
        // Square ends, one unit either side of the line.
        #expect(band[0][0].x == 1 && band[0][3].x == 1)
        #expect(Set([band[0][0].y, band[0][3].y]) == [-1, 1])
        #expect(Set([band[1][1].x, band[1][2].x]) == [3, 5])
        // The corner is shared, and far enough out on the outside.
        #expect(band[0][1] == band[1][0] && band[0][2] == band[1][3])
        #expect(Set([band[0][1], band[0][2]]) == [Point(x: 5, y: -1), Point(x: 3, y: 1)])
    }
}
