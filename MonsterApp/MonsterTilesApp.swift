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
    @State private var library = LibraryStore()
    @State private var generator = GeneratorModel()

    var body: some View {
        TabView(selection: $screen) {
            TemplateView(model: template)
                .tabItem { Label("Template", systemImage: "square.and.pencil") }
                .tag(Screen.template)

            LibraryView(store: library)
            .tabItem { Label("Library", systemImage: "square.grid.2x2") }
            .tag(Screen.library)

            GeneratorView(model: generator, store: library, template: template) {
                screen = .template
            }
            .tabItem { Label("Generator", systemImage: "circle.hexagongrid") }
            .tag(Screen.generator)
        }
    }
}
