import MonsterKit
import TubeKit
import UIKit

/// Draws a template's pages: for each tile the cut line, how far the drawing
/// should run past it, where the solid's outline crosses, and which side of
/// each crossing is inside.
enum TemplateRenderer {
    /// One page as a PNG, counting pages from 0.
    nonisolated static func png(of template: SheetTemplate, page: Int) -> Data? {
        image(of: template, page: page).pngData()
    }

    nonisolated static func image(of template: SheetTemplate, page: Int) -> UIImage {
        let layout = template.layout
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: layout.pageWidth, height: layout.pageHeight)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let codes = template.codes(onPage: page)
            for index in 0..<layout.tilesPerPage {
                drawCellMarks(index, layout: layout, in: context)
                if index < codes.count {
                    draw(codes[index], cell: index, layout: layout, in: context)
                }
            }

            let label = "\(template.name)  ·  page \(page + 1) of \(template.pageCount)  ·  "
                + (template.portsPerEdge == 1 ? "1 port" : "\(template.portsPerEdge) ports")
            let inset = CGFloat(layout.cellSize) * 0.02
            text(label, size: CGFloat(layout.cellSize) * 0.035, colour: guide)
                .draw(at: CGPoint(x: inset, y: inset))
        }
    }

    private static let guide = UIColor(white: 0.55, alpha: 1)
    private static let cut = UIColor(white: 0.3, alpha: 1)
    private static let inside = UIColor(red: 0.96, green: 0.72, blue: 0.80, alpha: 1)
    private static let shape = TileShape.hexagon

    /// A small cross at each corner of the cell, to line pages up by.
    private static func drawCellMarks(_ index: Int, layout: SheetLayout, in context: CGContext) {
        let origin = layout.cellOrigin(index)
        let side = CGFloat(layout.cellSize)
        let arm = side * 0.03
        context.setStrokeColor(guide.cgColor)
        context.setLineWidth(max(1, side * 0.0015))
        for corner in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
            let x = CGFloat(origin.x) + side * corner.0
            let y = CGFloat(origin.y) + side * corner.1
            context.move(to: CGPoint(x: x - arm, y: y))
            context.addLine(to: CGPoint(x: x + arm, y: y))
            context.move(to: CGPoint(x: x, y: y - arm))
            context.addLine(to: CGPoint(x: x, y: y + arm))
        }
        context.strokePath()
    }

    private static func draw(_ code: SolidCode, cell: Int, layout: SheetLayout, in context: CGContext) {
        let center = layout.cellCenter(cell)
        let scale = layout.scale
        let outer = 1 + SheetLayout.bleed
        func point(_ point: Point, factor: Double = 1) -> CGPoint {
            CGPoint(x: center.x + point.x * factor * scale, y: center.y + point.y * factor * scale)
        }
        let hair = max(1, CGFloat(layout.tileWidth) * 0.002)
        let ports = code.portsPerEdge

        // The run-over band, tinted where it is inside the solid.
        context.setFillColor(inside.cgColor)
        for edge in 0..<shape.edgeCount {
            let stops = [shape.corner(edge)]
                + (0..<ports).map { shape.position(of: Port(edge: edge, slot: $0), portsPerEdge: ports) }
                + [shape.corner(edge + 1)]
            for (index, isInside) in code.pieces(ofEdge: edge).enumerated() where isInside {
                context.addLines(between: [
                    point(stops[index]), point(stops[index + 1]),
                    point(stops[index + 1], factor: outer), point(stops[index], factor: outer),
                ])
                context.closePath()
            }
        }
        context.fillPath()

        // How far the drawing should run.
        context.setStrokeColor(guide.cgColor)
        context.setLineWidth(hair)
        context.setLineDash(phase: 0, lengths: [hair * 6, hair * 6])
        context.addLines(between: shape.corners.map { point($0, factor: outer) })
        context.closePath()
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])

        // The cut line.
        context.setStrokeColor(cut.cgColor)
        context.setLineWidth(hair * 1.5)
        context.addLines(between: shape.corners.map { point($0) })
        context.closePath()
        context.strokePath()

        // Where the outline crosses, square to the edge and at the weight
        // to draw it.
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(CGFloat(layout.tileWidth) * 0.03)
        context.setLineCap(.butt)
        for port in code.crossings.occupiedPorts {
            let at = shape.position(of: port, portsPerEdge: ports)
            let inward = shape.inwardDirection(edge: port.edge)
            context.move(to: point(at + inward * 0.2))
            context.addLine(to: point(at - inward * (SheetLayout.bleed * shape.inradius)))
        }
        context.strokePath()

        // The tile's code, under the tile.
        let label = text(code.description, size: CGFloat(layout.cellSize) * 0.03, colour: guide)
        let origin = layout.cellOrigin(cell)
        label.draw(at: CGPoint(
            x: center.x - label.size().width / 2,
            y: CGFloat(origin.y + layout.cellSize) - label.size().height - CGFloat(layout.cellSize) * 0.012
        ))
    }

    private static func text(_ string: String, size: CGFloat, colour: UIColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: UIFont.monospacedSystemFont(ofSize: size, weight: .regular),
            .foregroundColor: colour,
        ])
    }
}

/// Writes a template's pages into a folder and keeps a record of it.
enum TemplateExport {
    struct Outcome: Sendable {
        var pages = 0
        var error: String?
    }

    /// A name safe to use for a file.
    nonisolated static func fileName(for name: String) -> String {
        let cleaned = name
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Sheet" : cleaned
    }

    /// Writes one PNG per page, and the template itself beside them so the
    /// drawn pages can be matched to their tiles on any device. Files of the
    /// same name are replaced.
    nonisolated static func write(_ template: SheetTemplate, to folder: URL) -> Outcome {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let base = fileName(for: template.name)
        var outcome = Outcome()
        do {
            for page in 0..<template.pageCount {
                guard let data = TemplateRenderer.png(of: template, page: page) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try data.write(to: folder.appendingPathComponent("\(base) pg\(page + 1).png"), options: .atomic)
                outcome.pages += 1
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(template)
                .write(to: folder.appendingPathComponent("\(base).json"), options: .atomic)
        } catch {
            outcome.error = error.localizedDescription
        }
        return outcome
    }
}

/// The templates that have been exported, kept so a drawn page can be
/// matched back to its tiles.
enum TemplateStore {
    private static var url: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return base.appendingPathComponent("MonsterTiles", isDirectory: true)
            .appendingPathComponent("templates.json")
    }

    static func load() -> [SheetTemplate] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SheetTemplate].self, from: data)) ?? []
    }

    /// Adds a template, replacing an earlier one of the same name.
    static func add(_ template: SheetTemplate) {
        guard let url else { return }
        var all = load().filter { $0.name != template.name }
        all.append(template)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? encoder.encode(all).write(to: url, options: .atomic)
    }
}
