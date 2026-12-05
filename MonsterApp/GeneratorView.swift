import MonsterKit
import SwiftUI
import UniformTypeIdentifiers

/// The generator: a grid filled from the current library, beside its
/// controls on wide screens and above them on narrow ones.
struct GeneratorView: View {
    @Bindable var model: GeneratorModel
    var store: LibraryStore
    var template: TemplateModel
    /// Shows the Template tab, after missing tiles are sent to it.
    var showTemplate: () -> Void

    @State private var showsWanted = false
    @State private var export: PNGFile?
    @State private var isExporting = false
    @State private var isPreparing = false
    @State private var report: String?

    /// Drawings are made for white paper, so the grid sits on a light card
    /// in dark mode too.
    private static let card = Color(red: 0.99, green: 0.98, blue: 0.95)

    var body: some View {
        Group {
            if let library = store.current {
                GeometryReader { proxy in
                    let isWide = proxy.size.width > proxy.size.height
                    let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                    layout {
                        canvas(library)
                        panel(library)
                            .padding(16)
                            .frame(maxWidth: isWide ? 340 : 560)
                            .frame(maxWidth: isWide ? nil : .infinity, maxHeight: isWide ? .infinity : nil)
                            .background(.background)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Nothing to arrange yet", systemImage: "circle.hexagongrid",
                    description: Text("Import drawn tiles in the Library tab, and the generator fills a grid with them.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(MonsterPalette.paper.ignoresSafeArea())
        .task(id: model.request(for: store.current)) {
            await model.run(model.request(for: store.current))
        }
        .sheet(isPresented: $showsWanted) {
            if let composition = model.composition {
                WantedView(wanted: composition.wanted(flipping: model.settings.allowsFlips)) { codes in
                    template.choose(
                        codes, portsPerEdge: composition.portsPerEdge, flipsMatter: !model.settings.allowsFlips
                    )
                    showsWanted = false
                    showTemplate()
                }
            }
        }
        .fileExporter(
            isPresented: $isExporting, document: export, contentType: .png,
            defaultFilename: (store.current?.name ?? "Monster") + " grid"
        ) { result in
            if case .failure(let error) = result { report = error.localizedDescription }
            export = nil
        }
        .alert("Could not save the picture", isPresented: Binding(
            get: { report != nil }, set: { if !$0 { report = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(report ?? "")
        }
    }

    private func canvas(_ library: MonsterLibrary) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                Text(library.name).font(.headline)
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 10)

            ZStack {
                if let picture = model.picture {
                    Image(uiImage: picture)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Self.card))
                        .accessibilityLabel("The filled grid")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding([.horizontal, .bottom], 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var summary: String {
        guard let composition = model.composition else { return "Filling…" }
        let cells = composition.placed.count + composition.gaps.count
        let drawn = composition.placed.values.filter { $0.drawing != nil }.count
        let gaps = composition.gaps.count
        return "\(cells) cells · \(drawn) drawn"
            + (gaps == 0 ? " · no gaps" : " · \(gaps) \(gaps == 1 ? "gap" : "gaps")")
    }

    private func panel(_ library: MonsterLibrary) -> some View {
        VStack(spacing: 12) {
            Stepper(value: $model.settings.rings, in: GeneratorModel.ringRange) {
                LabeledContent("Size", value: "\(MonsterComposition.cells(rings: model.settings.rings).count) cells")
            }
            LabeledContent("Empty space") {
                Slider(value: $model.settings.emptiness, in: 0...0.9)
                    .frame(maxWidth: 190)
                    .accessibilityLabel("Empty space")
            }
            Toggle("Flip drawings", isOn: $model.settings.allowsFlips)
            Toggle("Keep solids off the rim", isOn: $model.settings.closesRim)

            HStack(spacing: 10) {
                Button {
                    model.shuffle()
                } label: {
                    Label("Generate", systemImage: "dice").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    showsWanted = true
                } label: {
                    Label("Missing", systemImage: "puzzlepiece.extension")
                }
                .buttonStyle(.bordered)
                .disabled(model.composition?.gaps.isEmpty ?? true)

                Menu {
                    ForEach(GeneratorModel.exportWidths(rings: model.settings.rings), id: \.self) { width in
                        let size = CompositionRenderer.size(rings: model.settings.rings, tileWidth: Double(width))
                        Button("\(String(width)) px tiles · \(String(Int(size.width))) × \(String(Int(size.height)))") {
                            save(library, tileWidth: width)
                        }
                    }
                } label: {
                    if isPreparing {
                        ProgressView()
                    } else {
                        Label("Save", systemImage: "square.and.arrow.down").labelStyle(.iconOnly)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(model.composition == nil || isPreparing)
                .accessibilityLabel("Save as a PNG")
            }
            .controlSize(.large)
        }
    }

    private func save(_ library: MonsterLibrary, tileWidth: Int) {
        guard let composition = model.composition else { return }
        isPreparing = true
        Task {
            let id = library.id
            let data = await Task.detached(priority: .userInitiated) {
                GeneratorModel.png(of: composition, library: id, tileWidth: tileWidth)
            }.value
            isPreparing = false
            if let data {
                export = PNGFile(data: data)
                isExporting = true
            } else {
                report = "The picture could not be made."
            }
        }
    }
}

/// A finished PNG, handed to the system's save sheet.
struct PNGFile: FileDocument {
    static let readableContentTypes: [UTType] = [.png]
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// The tiles a fill is missing, with a way to put them on the next
/// template.
private struct WantedView: View {
    var wanted: [MonsterComposition.Wanted]
    var addToTemplate: ([SolidCode]) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(wanted) { item in
                        HStack(spacing: 14) {
                            SolidGuideView(code: item.code)
                                .frame(width: 64, height: 64)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.code.description).font(.body.monospaced())
                                Text(item.count == 1 ? "Would fill 1 gap" : "Would fill \(item.count) gaps")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("These are the tiles this grid has gaps for. Another fill may ask for others.")
                }
            }
            .navigationTitle(wanted.count == 1 ? "1 missing tile" : "\(wanted.count) missing tiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to template") { addToTemplate(wanted.map(\.code)) }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
