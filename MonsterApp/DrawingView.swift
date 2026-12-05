import ImageIO
import MonsterKit
import SwiftUI
import UIKit

/// A drawn tile's picture, loaded small enough for the size it is shown at.
struct DrawingView: View {
    var library: UUID
    var drawing: TileDrawing
    /// The longest side to load, in pixels.
    var pixels: Int = 320

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: drawing.id) {
            let url = LibraryStore.pictureURL(library: library, drawing: drawing.id)
            let size = pixels
            image = await Task.detached { Self.thumbnail(at: url, pixels: size) }.value
        }
        .accessibilityLabel("Drawing of tile \(drawing.code)")
    }

    private nonisolated static func thumbnail(at url: URL, pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
