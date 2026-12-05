import Foundation
import MonsterKit
import Observation
import UIKit

/// The generator's settings and its latest fill.
@Observable @MainActor
final class GeneratorModel {
    var settings = MonsterFill.Settings()
    /// Changes each time a new arrangement is asked for.
    private(set) var seed = UInt64.random(in: 0...UInt64.max)

    private(set) var composition: MonsterComposition?
    /// The fill as shown on screen, gaps marked.
    private(set) var picture: UIImage?
    private(set) var isWorking = false

    static let ringRange = 1...8

    func shuffle() {
        seed = UInt64.random(in: 0...UInt64.max)
    }

    /// Everything a fill depends on; a new fill is made when it changes.
    struct Request: Hashable {
        var library: MonsterLibrary?
        var settings: MonsterFill.Settings
        var seed: UInt64
    }

    func request(for library: MonsterLibrary?) -> Request {
        Request(library: library, settings: settings, seed: seed)
    }

    func run(_ request: Request) async {
        guard let library = request.library else {
            composition = nil
            picture = nil
            return
        }
        isWorking = true
        let result = await Task.detached(priority: .userInitiated) {
            let composition = MonsterFill.fill(from: library, settings: request.settings, seed: request.seed)
            // Small enough to draw quickly however large the grid is.
            let width = min(280, 2 * 2600 / (3 * Double(composition.rings) + 2))
            let pictures = CompositionRenderer.pictures(for: composition, library: library.id, tileWidth: width)
            let image = CompositionRenderer.image(
                of: composition, pictures: pictures, tileWidth: width, marksGaps: true
            )
            return (composition, image)
        }.value
        guard !Task.isCancelled else { return }
        composition = result.0
        picture = result.1
        isWorking = false
    }

    /// The fill as a PNG with a clear background and gaps left empty.
    nonisolated static func png(of composition: MonsterComposition, library: UUID, tileWidth: Int) -> Data? {
        let width = Double(tileWidth)
        let pictures = CompositionRenderer.pictures(for: composition, library: library, tileWidth: width)
        return CompositionRenderer.image(
            of: composition, pictures: pictures, tileWidth: width, marksGaps: false
        ).pngData()
    }

    /// Tile widths a fill of this size can be saved at without the picture
    /// growing too large to hold in memory.
    static func exportWidths(rings: Int) -> [Int] {
        [256, 512, 1024, 2048].filter { width in
            let size = CompositionRenderer.size(rings: rings, tileWidth: Double(width))
            return size.width * size.height <= 48_000_000
        }
    }
}
