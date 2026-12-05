import ImageIO
import MonsterKit
import TubeKit
import UIKit

/// Draws a filled grid as one picture with a clear background: each drawing
/// flipped and turned into its cell and cut to its hexagon.
enum CompositionRenderer {
    private static let shape = TileShape.hexagon

    /// The picture's size in pixels for a tile of the given width.
    nonisolated static func size(rings: Int, tileWidth: Double) -> CGSize {
        let radius = tileWidth / 2
        return CGSize(
            width: ((3 * Double(rings) + 2) * radius).rounded(.up),
            height: ((2 * Double(rings) + 1) * 2 * shape.inradius * radius).rounded(.up)
        )
    }

    /// Loads the drawings a composition uses, no larger than a tile of the
    /// given width needs.
    nonisolated static func pictures(
        for composition: MonsterComposition, library: UUID, tileWidth: Double
    ) -> [UUID: CGImage] {
        let pixels = Int((tileWidth * (1 + SheetLayout.bleed)).rounded(.up))
        var result: [UUID: CGImage] = [:]
        for id in Set(composition.placed.values.compactMap(\.drawing)) {
            let url = LibraryStore.pictureURL(library: library, drawing: id)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { continue }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ]
            result[id] = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        return result
    }

    /// The composition as a picture. With `marksGaps`, each gap shows the
    /// tile that is missing; without, gaps are left clear.
    nonisolated static func image(
        of composition: MonsterComposition, pictures: [UUID: CGImage], tileWidth: Double, marksGaps: Bool
    ) -> UIImage {
        let size = size(rings: composition.rings, tileWidth: tileWidth)
        let radius = tileWidth / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.interpolationQuality = .high
            func center(_ cell: HexCoord) -> CGPoint {
                let point = cell.center
                return CGPoint(x: size.width / 2 + point.x * radius, y: size.height / 2 + point.y * radius)
            }

            let side = tileWidth * (1 + SheetLayout.bleed)
            // Cut a hair outside the hexagon so neighbours leave no seam.
            let cut = hexagon(radius: radius + 0.5)
            for (cell, placement) in composition.placed.sorted(by: { $0.key < $1.key }) {
                guard let id = placement.drawing, let picture = pictures[id] else { continue }
                let middle = center(cell)
                context.saveGState()
                context.translateBy(x: middle.x, y: middle.y)
                context.rotate(by: Double(placement.transform.turns) * .pi / 3)
                if placement.transform.mirrored { context.scaleBy(x: -1, y: 1) }
                context.addPath(cut)
                context.clip()
                UIImage(cgImage: picture).draw(in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
                context.restoreGState()
            }

            guard marksGaps else { return }
            for (cell, code) in composition.gaps {
                let middle = center(cell)
                context.saveGState()
                context.translateBy(x: middle.x, y: middle.y)
                drawGap(code, radius: radius, in: context)
                context.restoreGState()
            }
        }
    }

    private static func hexagon(radius: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: shape.corners.map { CGPoint(x: $0.x * radius, y: $0.y * radius) })
        path.closeSubpath()
        return path
    }

    /// A missing tile: a dashed outline, a band where its rim is inside the
    /// solid, and a tick at each crossing.
    private static func drawGap(_ code: SolidCode, radius: Double, in context: CGContext) {
        let depth = 0.2
        let ports = code.portsPerEdge
        func point(_ point: Point, inset: Double = 0.04) -> CGPoint {
            CGPoint(x: point.x * (1 - inset) * radius, y: point.y * (1 - inset) * radius)
        }

        context.setFillColor(UIColor(red: 0.96, green: 0.72, blue: 0.80, alpha: 0.9).cgColor)
        for edge in 0..<shape.edgeCount {
            let stops = [shape.corner(edge)]
                + (0..<ports).map { shape.position(of: Port(edge: edge, slot: $0), portsPerEdge: ports) }
                + [shape.corner(edge + 1)]
            for (index, inside) in code.pieces(ofEdge: edge).enumerated() where inside {
                context.addLines(between: [
                    point(stops[index]), point(stops[index + 1]),
                    point(stops[index + 1], inset: depth), point(stops[index], inset: depth),
                ])
                context.closePath()
                context.fillPath()
            }
            context.setStrokeColor(UIColor(white: 0.25, alpha: 1).cgColor)
            context.setLineWidth(max(1.5, radius * 0.05))
            context.setLineCap(.round)
            context.setLineDash(phase: 0, lengths: [])
            for slot in 0..<ports where code.crossings.isOccupied(Port(edge: edge, slot: slot)) {
                context.move(to: point(stops[slot + 1]))
                context.addLine(to: point(stops[slot + 1], inset: depth))
                context.strokePath()
            }
        }

        context.setStrokeColor(UIColor(red: 0.80, green: 0.25, blue: 0.42, alpha: 1).cgColor)
        context.setLineWidth(max(1, radius * 0.03))
        context.setLineDash(phase: 0, lengths: [radius * 0.12, radius * 0.1])
        context.addLines(between: shape.corners.map { point($0) })
        context.closePath()
        context.strokePath()
    }
}
