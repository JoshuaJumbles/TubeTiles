import Foundation

/// Writes a maze as an SVG drawing built for editing in a vector tool.
///
/// The drawing is in named groups, back to front:
///
/// - `cells`: the outline of each tile, cut off at the bounds if there are
///   any.
/// - `bounds`: the outline of the maze's mask, if it has one. The page is
///   then cropped to the mask.
/// - `walls`: every path as one continuous line, at full pipe width.
/// - `tubes`: the same lines again, narrower, forming the pipe interiors.
/// - `rooms`: the circular rooms.
/// - `openings`: the open pipe ends at the entrance and exit, if any.
/// - `crossings`: a piece of the upper pipe at each crossing, drawn last
///   so it bridges the pipe beneath. Each piece is clipped to the width of
///   the pipe beneath, so it covers exactly the place the two overlap.
///
/// Each path is a single outline that runs through every tile it visits, so
/// restyling the `walls` or `tubes` group restyles whole paths at once.
public enum MazeSVG {
    public struct Options: Sendable {
        /// Size of one tile's circumradius, in SVG units.
        public var cellSize = 100.0
        public var padding = 40.0
        public var ink = "#141414"
        public var tube = "#ffffff"
        /// Fill for the page, or nil for a transparent background.
        public var background: String? = nil
        public var includesCells = true
        /// Whether a masked maze gets its mask drawn as an outline.
        public var includesBounds = true
        /// A tube colour per path, in the order of `Maze.paths`. Paths
        /// without an entry use `tube`.
        public var pathColors: [Int: String] = [:]
        /// The maze's name, written as the drawing's title so it travels
        /// with the file. Nil leaves the title out.
        public var title: String? = nil
        /// A line about the drawing, written as its description.
        public var note: String? = nil

        public init() {}
    }

    /// Text made safe to sit inside an SVG element.
    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// A file name for each drawing, from the mazes' names in order: the
    /// name with ".svg", less anything a file name cannot hold. The same
    /// name always gives the same file, so exporting a maze again replaces
    /// its earlier drawing. Where several mazes share a name, the later
    /// ones are numbered ("Maze 2.svg", "Maze 3.svg") so none is lost.
    public static func fileNames(for names: [String]) -> [String] {
        let cleaned = names.map { name in
            let safe = String(name.map { character in
                character == "/" || character == ":" || character == "\\" || character.isNewline ? "-" : character
            })
            let trimmed = safe.trimmingCharacters(in: .whitespaces.union(.controlCharacters))
                .drop { $0 == "." }
            return trimmed.isEmpty ? "Maze" : String(trimmed)
        }
        // Names that differ only in case would land on the same file.
        var taken = Set(cleaned.map { $0.lowercased() })
        var seen: Set<String> = []
        return cleaned.map { name in
            var choice = name
            if seen.contains(name.lowercased()) {
                var number = 2
                while taken.contains("\(name) \(number)".lowercased()) { number += 1 }
                choice = "\(name) \(number)"
                taken.insert(choice.lowercased())
            }
            seen.insert(choice.lowercased())
            return choice + ".svg"
        }
    }

    /// How far the pipe at an opening sticks out past the outline, in tile
    /// units.
    public static let openingLength = 0.3

    public static func render(_ maze: Maze, options: Options = Options()) -> String {
        let style = maze.style
        let scale = options.cellSize
        // The page fits the mask where there is one, and the whole hexagon
        // of cells where there is not.
        let bounds = maze.mask?.bounds
        let whole = maze.tiling.extent(radius: maze.radius)
        let across = bounds.map { $0.max.x - $0.min.x } ?? whole.width
        let tall = bounds.map { $0.max.y - $0.min.y } ?? whole.height
        let middle = bounds.map { ($0.min + $0.max) * 0.5 } ?? .zero
        let width = across * scale + options.padding * 2
        let height = tall * scale + options.padding * 2

        func place(_ point: Point) -> Point {
            Point(x: width / 2 + (point.x - middle.x) * scale, y: height / 2 + (point.y - middle.y) * scale)
        }
        func place(_ local: Point, in coord: HexCoord) -> Point {
            place(maze.frame(of: coord).place(local))
        }
        func number(_ value: Double) -> String {
            String(format: "%.2f", value)
        }
        func text(_ point: Point) -> String {
            "\(number(point.x)) \(number(point.y))"
        }

        let paths = maze.paths
        let weave = maze.weave()
        let outer = number(style.pipeWidth * scale)
        let inner = number((style.pipeWidth - style.wallThickness * 2) * scale)

        /// One path as SVG path data, running through each tile in turn.
        func data(for path: MazePath) -> String {
            var commands: [String] = []
            for step in path.steps {
                var segments = PipeShape(step.pipe, style: maze.style(at: step.coord)).segments
                if step.runsBackwards {
                    segments = segments.reversed().map { segment in
                        switch segment {
                        case let .line(start, end): .line(end, start)
                        case let .cubic(start, c1, c2, end): .cubic(end, control1: c2, control2: c1, start)
                        }
                    }
                }
                for segment in segments {
                    switch segment {
                    case let .line(start, end):
                        if commands.isEmpty { commands.append("M \(text(place(start, in: step.coord)))") }
                        commands.append("L \(text(place(end, in: step.coord)))")
                    case let .cubic(start, c1, c2, end):
                        if commands.isEmpty { commands.append("M \(text(place(start, in: step.coord)))") }
                        commands.append(
                            "C \(text(place(c1, in: step.coord))) \(text(place(c2, in: step.coord))) \(text(place(end, in: step.coord)))"
                        )
                    }
                }
            }
            if path.isClosed { commands.append("Z") }
            return commands.joined(separator: " ")
        }

        func tubeColor(_ index: Int?) -> String {
            index.flatMap { options.pathColors[$0] } ?? options.tube
        }

        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(
            #"<svg xmlns="http://www.w3.org/2000/svg" width="\#(number(width))" height="\#(number(height))" viewBox="0 0 \#(number(width)) \#(number(height))">"#
        )
        if let title = options.title {
            lines.append("  <title>\(escaped(title))</title>")
        }
        if let note = options.note {
            lines.append("  <desc>\(escaped(note))</desc>")
        }
        if let background = options.background {
            lines.append(#"  <rect id="background" width="100%" height="100%" fill="\#(background)"/>"#)
        }

        /// Each shape of the mask as a rectangle on the page.
        func maskRects(subtracting: Bool) -> [String] {
            (maze.mask?.shapes ?? []).filter { $0.subtracts == subtracting }.map { shape in
                let corner = place(Point(x: shape.center.x - shape.width / 2, y: shape.center.y - shape.height / 2))
                return #"<rect x="\#(number(corner.x))" y="\#(number(corner.y))" width="\#(number(shape.width * scale))" height="\#(number(shape.height * scale))"/>"#
            }
        }
        if maze.mask != nil {
            lines.append("  <defs>")
            lines.append(#"    <clipPath id="bounds-clip">"#)
            for rect in maskRects(subtracting: false) { lines.append("      " + rect) }
            lines.append("    </clipPath>")
            lines.append("  </defs>")
        }

        if options.includesCells {
            let clip = maze.mask == nil ? "" : #" clip-path="url(#bounds-clip)""#
            lines.append(#"  <g id="cells" fill="none" stroke="\#(options.ink)" stroke-opacity="0.15" stroke-width="1"\#(clip)>"#)
            for coord in maze.coords where maze.cells[coord] != nil {
                let corners = maze.tiling.shape(of: coord).corners.map { text(place($0, in: coord)) }
                lines.append(#"    <polygon points="\#(corners.joined(separator: " "))"/>"#)
            }
            lines.append("  </g>")
        }

        if maze.mask != nil, options.includesBounds {
            lines.append(#"  <g id="bounds" fill="none" stroke="\#(options.ink)" stroke-width="\#(number(style.wallThickness * scale))">"#)
            for rect in maskRects(subtracting: false) + maskRects(subtracting: true) { lines.append("    " + rect) }
            lines.append("  </g>")
        }

        let allData = paths.paths.map(data)
        lines.append(
            #"  <g id="walls" fill="none" stroke="\#(options.ink)" stroke-width="\#(outer)" stroke-linecap="round" stroke-linejoin="round">"#
        )
        for (index, data) in allData.enumerated() {
            lines.append(#"    <path id="wall-\#(index + 1)" d="\#(data)"/>"#)
        }
        lines.append("  </g>")

        lines.append(#"  <g id="tubes" fill="none" stroke-width="\#(inner)" stroke-linecap="round" stroke-linejoin="round">"#)
        for (index, data) in allData.enumerated() {
            lines.append(#"    <path id="tube-\#(index + 1)" stroke="\#(tubeColor(index))" d="\#(data)"/>"#)
        }
        lines.append("  </g>")

        lines.append(#"  <g id="rooms">"#)
        for coord in maze.cells.keys.sorted() {
            for pipe in maze.cells[coord]?.oriented.pipes ?? [] {
                guard let room = PipeShape(pipe, style: maze.style(at: coord)).room else { continue }
                let center = place(room.center, in: coord)
                let position = #"cx="\#(number(center.x))" cy="\#(number(center.y))""#
                lines.append(#"    <circle \#(position) r="\#(number(room.diameter / 2 * scale))" fill="\#(options.ink)"/>"#)
                lines.append(
                    #"    <circle \#(position) r="\#(number((room.diameter / 2 - style.wallThickness) * scale))" fill="\#(tubeColor(paths.index(of: pipe, at: coord)))"/>"#
                )
            }
        }
        lines.append("  </g>")

        // A short length of open pipe outside the outline at each opening.
        if !maze.openings.isEmpty {
            lines.append(#"  <g id="openings" fill="none" stroke-linecap="butt">"#)
            for opening in maze.openings.sorted(by: { ($0.coord, $0.port) < ($1.coord, $1.port) }) {
                let outline = maze.tiling.shape(of: opening.coord)
                let start = outline.position(of: opening.port, portsPerEdge: maze.portsPerEdge)
                let outward = outline.inwardDirection(edge: opening.port.edge) * -1
                let end = start + outward * MazeSVG.openingLength
                let mouth = start + outward * (MazeSVG.openingLength + style.wallThickness)
                let index = paths.index(of: opening)
                lines.append(
                    #"    <path stroke="\#(options.ink)" stroke-width="\#(outer)" d="M \#(text(place(start, in: opening.coord))) L \#(text(place(end, in: opening.coord)))"/>"#
                )
                lines.append(
                    #"    <path stroke="\#(tubeColor(index))" stroke-width="\#(inner)" d="M \#(text(place(start, in: opening.coord))) L \#(text(place(mouth, in: opening.coord)))"/>"#
                )
            }
            lines.append("  </g>")
        }

        lines.append(#"  <g id="crossings" fill="none" stroke-linecap="butt" stroke-linejoin="round">"#)
        for (index, crossing) in weave.crossings.enumerated() {
            let cellStyle = maze.style(at: crossing.coord)
            let line = Polyline(PipeShape(crossing.over, style: cellStyle))
            let points = line.slice(from: crossing.overRange.lowerBound, to: crossing.overRange.upperBound)
                .map { text(place($0, in: crossing.coord)) }
            let data = "M " + points.joined(separator: " L ")
            // The piece is cut to the pipe underneath, so it covers the
            // place the two overlap and never a third pipe beside it.
            let beneath = Polyline(PipeShape(crossing.under, style: cellStyle))
            let cut = beneath.band(
                from: crossing.underRange.lowerBound, to: crossing.underRange.upperBound, width: cellStyle.pipeWidth
            ).map { corners in
                "M " + corners.map { text(place($0, in: crossing.coord)) }.joined(separator: " L ") + " Z"
            }.joined(separator: " ")
            lines.append(#"    <clipPath id="crossing-\#(index + 1)"><path d="\#(cut)"/></clipPath>"#)
            lines.append(#"    <g clip-path="url(#crossing-\#(index + 1))">"#)
            lines.append(#"      <path stroke="\#(options.ink)" stroke-width="\#(outer)" d="\#(data)"/>"#)
            lines.append(
                #"      <path stroke="\#(tubeColor(paths.index(of: crossing.over, at: crossing.coord)))" stroke-width="\#(inner)" d="\#(data)"/>"#
            )
            lines.append("    </g>")
        }
        lines.append("  </g>")
        lines.append("</svg>")
        return lines.joined(separator: "\n") + "\n"
    }
}
