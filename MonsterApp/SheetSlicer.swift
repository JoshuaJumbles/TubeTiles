import CoreGraphics
import ImageIO
import MonsterKit
import TubeKit
import UIKit

/// Cuts a drawn page into its tiles, using the layout its template was
/// drawn from.
enum SheetSlicer {
    struct Slice: Sendable {
        var code: SolidCode
        var png: Data
    }

    struct Page: Sendable {
        var slices: [Slice] = []
        /// Cells with a tile on the template and nothing drawn in them.
        var blank = 0
        /// Whether the picture has no transparency at all, which means the
        /// background or the template layer was left showing.
        var isOpaque = false
    }

    enum Failure: LocalizedError {
        case unreadable
        case wrongShape(expected: String, found: String)

        var errorDescription: String? {
            switch self {
            case .unreadable:
                "The picture could not be read."
            case .wrongShape(let expected, let found):
                "The picture is \(found) pixels, which is not the shape of the template page (\(expected))."
            }
        }
    }

    /// Cuts one page. The picture may be any size as long as it has the
    /// page's proportions.
    nonisolated static func slice(pictureAt url: URL, template: SheetTemplate, page: Int) throws -> Page {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw Failure.unreadable }

        let layout = template.layout
        let wanted = Double(layout.pageWidth) / Double(layout.pageHeight)
        let found = Double(picture.width) / Double(picture.height)
        guard abs(found - wanted) / wanted < 0.01 else {
            throw Failure.wrongShape(
                expected: "\(layout.pageWidth) × \(layout.pageHeight)",
                found: "\(picture.width) × \(picture.height)"
            )
        }
        let factor = Double(picture.width) / Double(layout.pageWidth)

        var result = Page()
        result.isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
        for (index, code) in template.codes(onPage: page).enumerated() {
            if let png = cut(index, from: picture, layout: layout, factor: factor) {
                result.slices.append(Slice(code: code, png: png))
            } else {
                result.blank += 1
            }
        }
        return result
    }

    /// One tile with its run-over, on a transparent square, or nil when
    /// nothing is drawn there.
    private static func cut(_ index: Int, from picture: CGImage, layout: SheetLayout, factor: Double) -> Data? {
        let box = layout.tileBox(index)
        let side = Int((box.side * factor).rounded())
        let crop = CGRect(
            x: (box.x * factor).rounded(), y: (box.y * factor).rounded(),
            width: CGFloat(side), height: CGFloat(side)
        )
        guard side > 0, let piece = picture.cropping(to: crop),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        // Keep the tile and its run-over; drop the rest of the cell. The
        // hexagon is the same upside down, so the flipped axis is harmless.
        let reach = Double(side) / 2
        let scale = reach / (1 + SheetLayout.bleed)
        let outline = TileShape.hexagon.corners.map {
            CGPoint(x: reach + $0.x * (1 + SheetLayout.bleed) * scale, y: reach + $0.y * (1 + SheetLayout.bleed) * scale)
        }
        context.addLines(between: outline)
        context.closePath()
        context.clip()
        context.interpolationQuality = .high
        context.draw(piece, in: CGRect(x: 0, y: 0, width: side, height: side))

        guard hasInk(context, side: side), let image = context.makeImage() else { return nil }
        return UIImage(cgImage: image).pngData()
    }

    /// Whether more than a speck of the square is drawn on.
    private static func hasInk(_ context: CGContext, side: Int) -> Bool {
        guard let data = context.data else { return false }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var marked = 0
        let needed = max(8, side * side / 2000)
        for index in 0..<(side * side) where pixels[index * 4 + 3] > 24 {
            marked += 1
            if marked >= needed { return true }
        }
        return false
    }
}

/// Reads drawn pages into a library.
enum SheetImport {
    struct Outcome: Sendable {
        var drawings: [TileDrawing] = []
        var blank = 0
        var opaquePages: [Int] = []
        var failures: [String] = []
    }

    /// Cuts each picture and writes its tiles into the library's folder.
    /// `pages` pairs a picture with the page it holds.
    nonisolated static func run(
        template: SheetTemplate, pages: [(url: URL, page: Int)], library: UUID
    ) -> Outcome {
        var outcome = Outcome()
        try? FileManager.default.createDirectory(
            at: LibraryStore.folder(for: library), withIntermediateDirectories: true
        )
        for entry in pages.sorted(by: { $0.page < $1.page }) {
            do {
                let page = try SheetSlicer.slice(pictureAt: entry.url, template: template, page: entry.page)
                if page.isOpaque { outcome.opaquePages.append(entry.page + 1) }
                outcome.blank += page.blank
                for slice in page.slices {
                    let drawing = TileDrawing(code: slice.code, sheet: template.name)
                    try slice.png.write(
                        to: LibraryStore.pictureURL(library: library, drawing: drawing.id), options: .atomic
                    )
                    outcome.drawings.append(drawing)
                }
            } catch {
                outcome.failures.append("Page \(entry.page + 1): \(error.localizedDescription)")
            }
        }
        return outcome
    }
}
