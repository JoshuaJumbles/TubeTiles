import SwiftUI
import TubeKit

/// The maze generator: the growing maze beside its controls on wide screens,
/// stacked on narrow ones.
struct GeneratorView: View {
    var model: GeneratorModel
    var archive: MazeArchive

    @State private var showsMazes = false
    @State private var showsPreview = false
    @State private var showsTools = false
    @State private var showsBuildSheet = false

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width > proxy.size.height
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                canvasArea
                if isWide {
                    ScrollView {
                        GeneratorPanel(model: model).padding(16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: 340)
                    .frame(maxHeight: .infinity)
                    .background(.background)
                } else {
                    GeneratorPanel(model: model)
                        .frame(maxWidth: 560)
                        .padding(16)
                        .frame(maxWidth: .infinity)
                        .background(.background)
                }
            }
        }
        .background(TilePalette.paper.ignoresSafeArea())
    }

    private var canvasArea: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text(model.summary)
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                // Always two lines tall, so the maze does not shift under
                // the finger when the wording changes.
                Text(model.message ?? hint)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.top, 10)
            .padding(.horizontal, 56)

            MazeCanvas(model: model)
                .overlay {
                    // Left out when open options squeeze the maze down to
                    // nothing, where it would sit on top of the title.
                    GeometryReader { area in
                        if area.size.height > 110 {
                            toolButton
                                .padding(10)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        }
                    }
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            Button { showsMazes = true } label: {
                Image(systemName: "folder")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(TilePalette.face))
                    .foregroundStyle(Color.primary)
            }
            .accessibilityLabel("Saved mazes")
            .padding(.top, 6)
            .padding(.leading, 10)
        }
        .sheet(isPresented: $showsMazes) {
            MazesView(model: model, archive: archive)
        }
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 8) {
                Menu {
                    ShareLink(item: model.drawing, preview: SharePreview("TubeTiles maze.svg")) {
                        Label("Drawing (SVG)", systemImage: "scribble.variable")
                    }
                    Button { showsBuildSheet = true } label: {
                        Label("Build sheet (PDF)", systemImage: "list.number")
                    }
                } label: {
                    cornerButton("square.and.arrow.up")
                }
                .accessibilityLabel("Export")

                Button { showsPreview = true } label: {
                    cornerButton("eye")
                }
                .accessibilityLabel("Preview")
            }
            .disabled(model.maze.cells.isEmpty)
            .opacity(model.maze.cells.isEmpty ? 0.4 : 1)
            .padding(.top, 6)
            .padding(.trailing, 10)
        }
        .sheet(isPresented: $showsBuildSheet) {
            BuildSheetView(maze: model.maze)
        }
        .fullScreenCover(isPresented: $showsPreview) {
            MazePreview(maze: model.maze)
        }
    }

    private func cornerButton(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .frame(width: 40, height: 40)
            .background(Circle().fill(TilePalette.face))
            .foregroundStyle(Color.primary)
    }

    /// Shows the tool in use, and opens the choice of tools.
    private var toolButton: some View {
        Button { showsTools = true } label: {
            ToolBadge(title: model.tool.title, tint: model.tool.tint) {
                Image(systemName: model.tool.symbol)
                    .font(.title2)
                    .foregroundStyle(model.tool.tint)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tool: \(model.tool.title)")
        .popover(isPresented: $showsTools) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 8), count: 3), spacing: 8) {
                ForEach(GeneratorModel.Tool.allCases, id: \.self) { tool in
                    ToolCell(title: tool.title, isSelected: model.tool == tool) {
                        model.tool = tool
                        showsTools = false
                    } icon: {
                        Image(systemName: tool.symbol)
                            .font(.title3)
                            .foregroundStyle(tool.tint)
                    }
                }
            }
            .padding(14)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var hint: String {
        switch model.tool {
        case .place:
            if model.maze.cells.isEmpty { return "Mazes grow from the middle and seal at the outline." }
            if !model.openCells.isEmpty { return "Dashed cells still need a tile. Tap one to fill it." }
            return "Tap a tile to swap it, or an empty cell to add one."
        case .delete:
            return "Tap a tile to remove it."
        case .endpoint:
            if model.hasBounds { return "Tap a cell to make it a goal, or to stop it being one." }
            return "Tap a cell for a goal, or just outside the outline for an entrance or exit."
        case .lock:
            return "Each colour is one path. Tap one to lock it out of merging, or to release it."
        case .deleteLoop:
            return "Each colour is one path. Tap a loop to take it out and leave the rest."
        case .design:
            return "Tap a cell to draw a tile for it in the editor."
        case .bounds:
            return "Drag to move the bounds. The cross is the centre that symmetry turns about."
        }
    }
}

extension GeneratorModel.Tool {
    var title: String {
        switch self {
        case .place: "Place"
        case .delete: "Delete"
        case .endpoint: "Endpoint"
        case .lock: "Lock loop"
        case .deleteLoop: "Delete loop"
        case .design: "Design"
        case .bounds: "Bounds"
        }
    }

    var symbol: String {
        switch self {
        case .place: "hexagon"
        case .delete: "trash"
        case .endpoint: "scope"
        case .lock: "lock"
        case .deleteLoop: "eraser"
        case .design: "pencil.and.outline"
        case .bounds: "rectangle.dashed"
        }
    }

    var tint: Color {
        self == .delete || self == .deleteLoop ? TilePalette.negative : .accentColor
    }
}

/// Controls for the generator: growing, symmetry and size. Hand edits are
/// made with the tool chosen on the canvas.
private struct GeneratorPanel: View {
    @Bindable var model: GeneratorModel
    @State private var showsOptions = false

    private func name(_ symmetry: Symmetry) -> String {
        switch symmetry {
        case .none: "None"
        case .mirror: "Mirror"
        case .half: "Half turn"
        case .third: "Third turn"
        case .sixth: "Sixth turn"
        case .quarter: "Quarter turn"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Button { model.step() } label: {
                    Label("Step", systemImage: "forward.frame").frame(maxWidth: .infinity)
                }
                .disabled(model.isRunning)
                Button { model.toggleRunning() } label: {
                    Label(
                        model.activity == .growing ? "Pause" : "Grow",
                        systemImage: model.activity == .growing ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { model.fill() } label: {
                    Label("Fill", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)

            HStack(spacing: 10) {
                Button { model.toggleMerging() } label: {
                    Label(
                        model.activity == .merging ? "Pause" : "Merge loops",
                        systemImage: model.activity == .merging ? "pause.fill" : "arrow.triangle.merge"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.maze.isSealed)

                Toggle(isOn: $model.showsPaths) {
                    Label("Paths", systemImage: "paintpalette")
                }
                .toggleStyle(.button)
                .buttonStyle(.bordered)

                Button(role: .destructive) { model.clear() } label: {
                    Label("Clear", systemImage: "xmark.square")
                }
                .buttonStyle(.bordered)
                .labelStyle(.titleOnly)
                .disabled(model.maze.cells.isEmpty)
            }

            // Left out where the grid has no symmetry to offer.
            if model.maze.tiling.symmetries.count > 1 {
            LabeledContent("Symmetry") {
                Picker("Symmetry", selection: $model.symmetry) {
                    ForEach(model.maze.tiling.symmetries, id: \.self) { Text(name($0)).tag($0) }
                }
                .pickerStyle(.menu)
            }
            }

            if model.hasBounds {
                Stepper(
                    "\(model.boundsColumns) tiles wide · \(model.maze.cellCount) cells",
                    value: Binding(get: { model.boundsColumns }, set: { model.setBoundsColumns($0) }),
                    in: GeneratorModel.boundsColumnRange
                )
            } else {
                Stepper(
                    "Radius \(model.radius) · \(model.maze.cellCount) cells",
                    value: Binding(get: { model.radius }, set: { model.setRadius($0) }),
                    in: GeneratorModel.radiusRange
                )
            }

            DisclosureGroup("Options", isExpanded: $showsOptions) {
                VStack(alignment: .leading, spacing: 14) {
                    LibraryChoice(libraries: model.libraries, selectedID: model.currentLibrary.id) {
                        model.chooseLibrary($0)
                    }

                    // A library of several shapes can be laid more than
                    // one way.
                    if model.tilings.count > 1 {
                        LabeledContent("Tiling") {
                            Picker("Tiling", selection: Binding(
                                get: { model.maze.tiling }, set: { model.setTiling($0) }
                            )) {
                                ForEach(model.tilings, id: \.self) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Keep inside a rectangle", isOn: Binding(
                            get: { model.hasBounds }, set: { model.setBounds($0) }
                        ))
                        if model.hasBounds {
                            LabeledContent("Proportions") {
                                Picker("Proportions", selection: Binding(
                                    get: { model.boundsAspect }, set: { model.setBoundsAspect($0) }
                                )) {
                                    ForEach(GeneratorModel.BoundsAspect.allCases) { Text($0.title).tag($0) }
                                }
                                .pickerStyle(.menu)
                            }
                            if model.boundsAspect != .square {
                                Picker("Orientation", selection: Binding(
                                    get: { model.boundsAreUpright }, set: { model.setBoundsUpright($0) }
                                )) {
                                    Text("Upright").tag(true)
                                    Text("Sideways").tag(false)
                                }
                                .pickerStyle(.segmented)
                            }
                            Text("No pipe crosses the rectangle. Move it with the Bounds tool.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !model.hasBounds {
                    VStack(alignment: .leading, spacing: 6) {
                        if model.maze.openings.isEmpty {
                            Button { model.addOpposedOpenings() } label: {
                                Label("Add entrance and exit", systemImage: "arrow.left.and.right")
                                    .frame(maxWidth: .infinity)
                            }
                        } else {
                            Button(role: .destructive) { model.removeOpenings() } label: {
                                Label("Remove entrance and exit", systemImage: "xmark")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        Text("Or place each end yourself with the Endpoint tool.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.bordered)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if model.maze.goals.isEmpty {
                            Button { model.addCentreGoal() } label: {
                                Label("Add a goal in the middle", systemImage: "scope")
                                    .frame(maxWidth: .infinity)
                            }
                        } else {
                            Button(role: .destructive) { model.removeGoals() } label: {
                                Label(model.maze.goals.count == 1 ? "Remove the goal" : "Remove goals", systemImage: "xmark")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        Text("A goal ends a path in a room. The Endpoint tool makes any cell one.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.bordered)

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Make up tiles the library lacks", isOn: $model.allowsGeneratedTiles)
                        if model.allowsGeneratedTiles, let library = model.activeLibrary {
                            if library.allowedKinds.count < PipeKind.allCases.count {
                                Text("Made-up tiles use only this library's kinds: "
                                    + PipeKind.allCases.filter(library.allowedKinds.contains).map(\.shortTitle).joined(separator: ", ") + ".")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            if !library.deadPorts.isEmpty {
                                Text("They also keep off the ports this library has switched off.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Reuse tiles where possible", isOn: $model.prefersReuse)
                        Text("Each cell first tries the tiles already in the maze, the most used first, and takes a new one only when none fits. It applies to tiles placed from now on.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if model.allowsGeneratedTiles {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Spread").font(.subheadline)
                            Slider(value: $model.growth, in: 0...1) {
                                Text("Spread")
                            } minimumValueLabel: {
                                Image(systemName: "circle.dotted")
                            } maximumValueLabel: {
                                Image(systemName: "circle.hexagongrid.fill")
                            }
                        }
                    }
                }
                .padding(.top, 10)
            }

            VStack(alignment: .leading, spacing: 2) {
                if model.activeLibrary != nil {
                    Text("^[\(model.libraryTileCount) tile](inflect: true) in \u{201C}\(model.currentLibrary.name)\u{201D}")
                } else {
                    Text("\u{201C}\(model.currentLibrary.name)\u{201D} has \(GeneratorModel.describe(model.currentLibrary)) and this maze has \(model.mazeDescription), so its tiles are not used here.")
                }
                if !model.maze.cells.isEmpty {
                    Text("\(model.maze.cells.count - model.generatedTileCount) from the library, \(model.generatedTileCount) made up \u{00B7} \(model.differentTileCount) different")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    let archive = MazeArchive(folder: nil)
    GeneratorView(model: GeneratorModel(library: SampleData.library(), archive: archive), archive: archive)
}
