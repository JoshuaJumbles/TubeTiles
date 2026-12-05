import MonsterKit
import SwiftUI
import TubeKit

/// A diagram of a solid tile's code: the parts of the rim that are inside
/// the solid, and a tick where its outline crosses. The inside of the tile
/// is left empty, because the code does not say what is drawn there.
struct SolidGuideView: View {
    var code: SolidCode
    var outlineWidth: CGFloat = 1
    /// The border's colour, when it is not the usual one.
    var outlineColour: Color?

    private let shape = TileShape.hexagon
    /// How far the inside band and the ticks reach in from the rim, as a
    /// share of the way to the centre.
    private let depth = 0.24

    var body: some View {
        Canvas { context, size in
            let outline = shape.size
            let scale = min(
                (size.width - outlineWidth * 2) / outline.width,
                (size.height - outlineWidth * 2) / outline.height
            )
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            func point(_ point: Point, inset: Double = 0) -> CGPoint {
                CGPoint(
                    x: center.x + point.x * (1 - inset) * scale,
                    y: center.y + point.y * (1 - inset) * scale
                )
            }

            var hexagon = Path()
            hexagon.addLines(shape.corners.map { point($0) })
            hexagon.closeSubpath()
            context.fill(hexagon, with: .color(MonsterPalette.face))

            let ports = code.portsPerEdge
            var band = Path()
            var ticks = Path()
            for edge in 0..<shape.edgeCount {
                // The corner, each port, and the next corner.
                let stops = [shape.corner(edge)]
                    + (0..<ports).map { shape.position(of: Port(edge: edge, slot: $0), portsPerEdge: ports) }
                    + [shape.corner(edge + 1)]
                for (index, inside) in code.pieces(ofEdge: edge).enumerated() where inside {
                    band.addLines([
                        point(stops[index]), point(stops[index + 1]),
                        point(stops[index + 1], inset: depth), point(stops[index], inset: depth),
                    ])
                    band.closeSubpath()
                }
                for slot in 0..<ports where code.crossings.isOccupied(Port(edge: edge, slot: slot)) {
                    // Square to the edge, as the drawn line should cross it.
                    let start = stops[slot + 1]
                    let end = start + shape.inwardDirection(edge: edge) * (depth * shape.inradius)
                    ticks.move(to: point(start))
                    ticks.addLine(to: point(end))
                }
            }
            context.fill(band, with: .color(MonsterPalette.solid))
            context.stroke(
                ticks, with: .color(MonsterPalette.ink),
                style: StrokeStyle(lineWidth: max(1.5, scale * 0.045), lineCap: .round)
            )
            context.stroke(
                hexagon, with: .color(outlineColour ?? MonsterPalette.outline),
                style: StrokeStyle(lineWidth: outlineWidth, lineJoin: .round)
            )
        }
        .aspectRatio(shape.size.width / shape.size.height, contentMode: .fit)
        .accessibilityLabel("Tile \(code.description)")
    }
}
