import SwiftUI

@main
struct MonsterTilesApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// The app's top level, laid out like TubeTiles: where tiles are made, the
/// library they are kept in, and the generator that arranges them.
struct RootView: View {
    enum Screen: Hashable {
        case template, library, generator
    }

    @State private var screen: Screen = .template
    @State private var template = TemplateModel()

    var body: some View {
        TabView(selection: $screen) {
            TemplateView(model: template)
                .tabItem { Label("Template", systemImage: "square.and.pencil") }
                .tag(Screen.template)

            ComingLater(
                title: "No drawings yet",
                symbol: "square.grid.2x2",
                message: "Drawn sheets will be cut into tiles and kept here."
            )
            .tabItem { Label("Library", systemImage: "square.grid.2x2") }
            .tag(Screen.library)

            ComingLater(
                title: "Nothing to arrange yet",
                symbol: "circle.hexagongrid",
                message: "The generator will fill a grid from the tiles in the library."
            )
            .tabItem { Label("Generator", systemImage: "circle.hexagongrid") }
            .tag(Screen.generator)
        }
    }
}

/// A screen that is not built yet.
private struct ComingLater: View {
    var title: String
    var symbol: String
    var message: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(message))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MonsterPalette.paper.ignoresSafeArea())
    }
}
