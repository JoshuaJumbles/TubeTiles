import Foundation

/// A pipe's centre line as straight pieces, measured by distance along it
/// from the pipe's `a` end.
public struct Polyline: Hashable, Sendable {
    public let points: [Point]
    /// Distance from the start to each point.
    public let distances: [Double]

    public init(points: [Point]) {
        self.points = points
        var distances: [Double] = []
        var total = 0.0
        for (index, point) in points.enumerated() {
            if index > 0 { total += points[index - 1].distance(to: point) }
            distances.append(total)
        }
        self.distances = distances
    }

    public init(_ shape: PipeShape) {
        var points: [Point] = []
        for segment in shape.segments {
            for point in segment.flattened() where points.last != point {
                points.append(point)
            }
        }
        self.init(points: points)
    }

    public var length: Double { distances.last ?? 0 }

    public func point(at distance: Double) -> Point {
        guard let first = points.first else { return .zero }
        let target = min(max(distance, 0), length)
        for index in 1..<max(points.count, 1) where distances[index] >= target {
            let span = distances[index] - distances[index - 1]
            let t = span > 0 ? (target - distances[index - 1]) / span : 0
            return points[index - 1] + (points[index] - points[index - 1]) * t
        }
        return points.last ?? first
    }

    /// How far a point is from the nearest part of the line.
    public func distance(to point: Point) -> Double {
        guard points.count > 1 else { return points.first?.distance(to: point) ?? .infinity }
        var nearest = Double.infinity
        for index in 1..<points.count {
            let start = points[index - 1]
            let span = points[index] - start
            let length = span.x * span.x + span.y * span.y
            let offset = point - start
            let t = length > 0 ? min(max((offset.x * span.x + offset.y * span.y) / length, 0), 1) : 0
            nearest = min(nearest, point.distance(to: start + span * t))
        }
        return nearest
    }

    /// The shortest stretch of this line that takes in `range` and every
    /// part of the line closer than `width` to another line.
    func stretch(near other: Polyline, within width: Double, including range: ClosedRange<Double>) -> ClosedRange<Double> {
        var low = range.lowerBound
        var high = range.upperBound
        let step = width / 8
        let count = max(1, Int((length / step).rounded(.up)))
        for index in 0...count {
            let along = length * Double(index) / Double(count)
            guard along < low || along > high, other.distance(to: point(at: along)) < width else { continue }
            // One step further, since the edge lies between samples.
            low = min(low, max(0, along - step))
            high = max(high, min(length, along + step))
        }
        return low...high
    }

    /// A band of the given width along the stretch between two distances,
    /// as four-cornered pieces that share their ends, each listed the same
    /// way round. Together they cover what a stroke of that width with
    /// square ends would.
    public func band(from start: Double, to end: Double, width: Double) -> [[Point]] {
        let spine = slice(from: start, to: end).reduce(into: [Point]()) { result, point in
            if result.last.map({ $0.distance(to: point) > 1e-9 }) ?? true { result.append(point) }
        }
        guard spine.count > 1 else { return [] }
        func unit(_ vector: Point) -> Point {
            let length = (vector.x * vector.x + vector.y * vector.y).squareRoot()
            return length > 0 ? vector * (1 / length) : .zero
        }
        // At each point, the way across the band: square to the line at the
        // ends, and splitting the bend between the two sides at a joint.
        let across: [Point] = spine.indices.map { index in
            let before = index > 0 ? unit(spine[index] - spine[index - 1]) : nil
            let after = index < spine.count - 1 ? unit(spine[index + 1] - spine[index]) : nil
            let along = unit((before ?? after ?? .zero) + (after ?? before ?? .zero))
            let normal = Point(x: -along.y, y: along.x)
            // Wider at a bend, so each side stays the full distance out.
            let lean = before.map { $0.x * along.x + $0.y * along.y } ?? 1
            return normal * (width / 2 / max(lean, 0.5))
        }
        return (1..<spine.count).map { index in
            [
                spine[index - 1] + across[index - 1], spine[index] + across[index],
                spine[index] - across[index], spine[index - 1] - across[index - 1],
            ]
        }
    }

    /// The stretch of this line around `distance` that stays closer than
    /// `width` to another line, kept inside `limits`. For two pipes of that
    /// width, it is the part of this one that lies on top of the other.
    func stretch(around distance: Double, within width: Double, of other: Polyline, limits: ClosedRange<Double>) -> ClosedRange<Double> {
        func reach(_ direction: Double) -> Double {
            let limit = direction > 0 ? limits.upperBound : limits.lowerBound
            let step = width / 8
            var near = distance
            while true {
                var far = near + direction * step
                let atLimit = (far - limit) * direction >= 0
                if atLimit { far = limit }
                if other.distance(to: point(at: far)) >= width {
                    // The edge of the overlap is between the two; close in.
                    var inside = near
                    var outside = far
                    for _ in 0..<16 {
                        let middle = (inside + outside) / 2
                        if other.distance(to: point(at: middle)) >= width { outside = middle } else { inside = middle }
                    }
                    return outside
                }
                if atLimit { return limit }
                near = far
            }
        }
        return reach(-1)...reach(1)
    }

    /// The stretch of the line between two distances, including any corners
    /// in between.
    public func slice(from start: Double, to end: Double) -> [Point] {
        let low = min(max(min(start, end), 0), length)
        let high = min(max(max(start, end), 0), length)
        var result = [point(at: low)]
        for (index, distance) in distances.enumerated() where distance > low && distance < high {
            result.append(points[index])
        }
        result.append(point(at: high))
        return result
    }
}

/// A place where two pipes of one tile cross, and which goes over.
public struct Crossing: Hashable, Sendable {
    public var coord: HexCoord
    public var first: Pipe
    public var second: Pipe
    /// Where they cross, from the tile's centre in tile units.
    public var point: Point
    /// How far along each pipe's centre line the crossing is.
    public var firstDistance: Double
    public var secondDistance: Double
    /// Sine of the angle between the pipes. Near 0 for a glancing crossing.
    public var sharpness: Double
    public var firstIsOver: Bool
    /// The stretch of each pipe, by distance along it, that lies on top of
    /// the other pipe at this crossing. Where the same two pipes cross
    /// again while still overlapping, the stretch stops half way to the
    /// next crossing.
    public var firstRange: ClosedRange<Double>
    public var secondRange: ClosedRange<Double>
    /// The stretch of each pipe that the other's stretch lies on. Often the
    /// same as its own stretch, but longer where the pipe bends back
    /// towards the other one, as a corner pipe can.
    public var firstCut: ClosedRange<Double>
    public var secondCut: ClosedRange<Double>

    public var over: Pipe { firstIsOver ? first : second }
    public var under: Pipe { firstIsOver ? second : first }
    public var overDistance: Double { firstIsOver ? firstDistance : secondDistance }

    /// The stretch of the over pipe to redraw so it covers the pipe
    /// underneath: exactly the part where the two overlap.
    public var overRange: ClosedRange<Double> { firstIsOver ? firstRange : secondRange }

    /// The stretch of the under pipe the over pipe lies on. The redrawn
    /// piece is cut to this pipe's width along here, so it covers the
    /// overlap and nothing beside it.
    public var underRange: ClosedRange<Double> { firstIsOver ? secondCut : firstCut }

    /// Whether this crossing's redrawn piece must be drawn before
    /// `other`'s: its over pipe passes under at `other`, close enough that
    /// the piece reaches onto the pipe that goes over there.
    func mustPrecede(_ other: Crossing) -> Bool {
        guard coord == other.coord, over == other.under else { return false }
        return overRange.overlaps(other.underRange)
    }
}

/// Over and under for every crossing in a maze, chosen so that each path
/// goes over, under, over, under as it is followed.
public struct Weave: Sendable {
    public let crossings: [Crossing]
    /// Places where a path could not alternate and goes over twice, or under
    /// twice, in a row.
    ///
    /// Always zero when every path is a loop or ends on the outline. A path
    /// that ends inside the maze, at a goal, can make a few unavoidable:
    /// where a loop of the path encloses the end, the crossings on that loop
    /// cannot all alternate.
    public let conflicts: Int
    private let byCoord: [HexCoord: [Crossing]]

    init(crossings: [Crossing], conflicts: Int) {
        self.crossings = crossings
        self.conflicts = conflicts
        byCoord = Dictionary(grouping: crossings, by: \.coord)
    }

    public func crossings(at coord: HexCoord) -> [Crossing] {
        byCoord[coord] ?? []
    }
}

extension Tile {
    /// Every point where two of the tile's pipes cross. `firstIsOver` is set
    /// from stacking order: the pipe added later is on top.
    public func crossings(at coord: HexCoord = .origin) -> [Crossing] {
        let style = style
        let lines = pipes.map { Polyline(PipeShape($0, style: style)) }
        var result: [Crossing] = []
        for i in pipes.indices {
            for j in pipes.indices where j > i {
                let hits = Self.intersections(lines[i], lines[j])
                // Each pipe's overlap stops half way to the pair's next
                // crossing along it, so two crossings never share a stretch.
                func limits(_ distances: [Double], _ index: Int, length: Double) -> ClosedRange<Double> {
                    let here = distances[index]
                    let before = distances.filter { $0 < here }.max().map { ($0 + here) / 2 } ?? 0
                    let after = distances.filter { $0 > here }.min().map { ($0 + here) / 2 } ?? length
                    return min(before, here)...max(after, here)
                }
                let firsts = hits.map(\.firstDistance)
                let seconds = hits.map(\.secondDistance)
                for (index, hit) in hits.enumerated() {
                    let firstRange = lines[i].stretch(
                        around: hit.firstDistance, within: style.pipeWidth, of: lines[j],
                        limits: limits(firsts, index, length: lines[i].length)
                    )
                    let secondRange = lines[j].stretch(
                        around: hit.secondDistance, within: style.pipeWidth, of: lines[i],
                        limits: limits(seconds, index, length: lines[j].length)
                    )
                    result.append(Crossing(
                        coord: coord, first: pipes[i], second: pipes[j], point: hit.point,
                        firstDistance: hit.firstDistance, secondDistance: hit.secondDistance,
                        sharpness: hit.sharpness, firstIsOver: false,
                        firstRange: firstRange, secondRange: secondRange,
                        firstCut: lines[i].stretch(
                            near: Polyline(points: lines[j].slice(from: secondRange.lowerBound, to: secondRange.upperBound)),
                            within: style.pipeWidth, including: firstRange
                        ),
                        secondCut: lines[j].stretch(
                            near: Polyline(points: lines[i].slice(from: firstRange.lowerBound, to: firstRange.upperBound)),
                            within: style.pipeWidth, including: secondRange
                        )
                    ))
                }
            }
        }
        return result
    }

    private static func intersections(
        _ first: Polyline, _ second: Polyline
    ) -> [(point: Point, firstDistance: Double, secondDistance: Double, sharpness: Double)] {
        var hits: [(point: Point, firstDistance: Double, secondDistance: Double, sharpness: Double)] = []
        guard first.points.count > 1, second.points.count > 1 else { return hits }
        for i in 1..<first.points.count {
            let p = first.points[i - 1]
            let r = first.points[i] - p
            for j in 1..<second.points.count {
                let q = second.points[j - 1]
                let s = second.points[j] - q
                let cross = r.x * s.y - r.y * s.x
                guard abs(cross) > 1e-12 else { continue }
                let gap = q - p
                let t = (gap.x * s.y - gap.y * s.x) / cross
                let u = (gap.x * r.y - gap.y * r.x) / cross
                // A crossing exactly on a joint between two pieces can fall a
                // rounding error outside both of them, so each piece reaches
                // a hair past its ends. A crossing found twice that way is
                // counted once.
                let slack = 1e-9
                guard t >= -slack, t <= 1 + slack, u >= -slack, u <= 1 + slack else { continue }
                let point = p + r * min(max(t, 0), 1)
                if hits.contains(where: { $0.point.distance(to: point) < 1e-6 }) { continue }
                let lengths = (r.x * r.x + r.y * r.y).squareRoot() * (s.x * s.x + s.y * s.y).squareRoot()
                hits.append((
                    point,
                    first.distances[i - 1] + (first.distances[i] - first.distances[i - 1]) * t,
                    second.distances[j - 1] + (second.distances[j] - second.distances[j - 1]) * u,
                    lengths > 0 ? abs(cross) / lengths : 1
                ))
            }
        }
        return hits
    }
}

extension Maze {
    /// Works out an alternating weave for the whole maze.
    ///
    /// Following any path, consecutive crossings must differ: over then
    /// under. Each such pair is a constraint between two crossings, and the
    /// constraints are solved by fixing one crossing and letting the rest
    /// follow. For loops, and for paths that end on the outline, this always
    /// works out. A path ending at a goal inside the maze may leave a few
    /// constraints unmet; see `Weave.conflicts`.
    public func weave() -> Weave {
        var crossings: [Crossing] = []
        var indexesByPipe: [PortRef: [Int]] = [:]
        for coord in cells.keys.sorted() {
            guard let placed = cells[coord] else { continue }
            for crossing in placed.oriented.crossings(at: coord) {
                indexesByPipe[PortRef(coord: coord, port: crossing.first.a), default: []].append(crossings.count)
                indexesByPipe[PortRef(coord: coord, port: crossing.second.a), default: []].append(crossings.count)
                crossings.append(crossing)
            }
        }

        // links[c] holds (other crossing, whether the two must differ in
        // "first is over").
        var links: [[(other: Int, differ: Bool)]] = Array(repeating: [], count: crossings.count)
        for path in paths.paths {
            // Every crossing the path meets, in order, with whether the path
            // is that crossing's first pipe.
            var visits: [(crossing: Int, isFirst: Bool)] = []
            for step in path.steps {
                let here = (indexesByPipe[PortRef(coord: step.coord, port: step.pipe.a)] ?? []).map { index in
                    let isFirst = crossings[index].first == step.pipe
                    return (index, isFirst, isFirst ? crossings[index].firstDistance : crossings[index].secondDistance)
                }
                let forwards = !step.runsBackwards
                for visit in here.sorted(by: { forwards ? $0.2 < $1.2 : $0.2 > $1.2 }) {
                    visits.append((visit.0, visit.1))
                }
            }
            guard visits.count > 1 else { continue }
            let pairs = path.isClosed ? visits.count : visits.count - 1
            for index in 0..<pairs {
                let a = visits[index]
                let b = visits[(index + 1) % visits.count]
                // The path is over at a crossing when "first is over" matches
                // "the path is the first pipe". Alternating means that flips.
                let differ = a.isFirst == b.isFirst
                links[a.crossing].append((b.crossing, differ))
                links[b.crossing].append((a.crossing, differ))
            }
        }

        var assigned: [Bool?] = Array(repeating: nil, count: crossings.count)
        var conflicts = 0
        for start in crossings.indices where assigned[start] == nil {
            assigned[start] = true
            var queue = [start]
            while let current = queue.popLast() {
                guard let value = assigned[current] else { continue }
                for link in links[current] {
                    let wanted = link.differ ? !value : value
                    if let existing = assigned[link.other] {
                        if existing != wanted { conflicts += 1 }
                    } else {
                        assigned[link.other] = wanted
                        queue.append(link.other)
                    }
                }
            }
        }
        for index in crossings.indices {
            crossings[index].firstIsOver = assigned[index] ?? false
        }
        // Each broken constraint is seen from both of its ends.
        return Weave(crossings: Self.drawingOrder(crossings), conflicts: conflicts / 2)
    }

    /// Puts crossings in the order their redrawn pieces should be drawn.
    ///
    /// A piece is a length of pipe with square ends, so where crossings sit
    /// close together its end can reach onto a third pipe. If that pipe
    /// goes over this one, its own piece has to come later to cover the
    /// end. Crossings are otherwise left as they were; a ring of three
    /// pieces each needing to be first cannot be met and is left too.
    static func drawingOrder(_ crossings: [Crossing]) -> [Crossing] {
        var result: [Crossing] = []
        var start = 0
        // Crossings arrive grouped by cell, and only those in one cell can
        // touch.
        while start < crossings.count {
            var end = start
            while end < crossings.count, crossings[end].coord == crossings[start].coord { end += 1 }
            var waiting = Array(crossings[start..<end])
            while !waiting.isEmpty {
                let free = waiting.indices.first { candidate in
                    !waiting.indices.contains { $0 != candidate && waiting[$0].mustPrecede(waiting[candidate]) }
                }
                result.append(waiting.remove(at: free ?? 0))
            }
            start = end
        }
        return result
    }
}
