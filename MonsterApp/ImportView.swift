import MonsterKit
import SwiftUI
import UniformTypeIdentifiers

/// Brings drawn pages into a library: pick the template they were drawn on,
/// the pictures, and the library to add the tiles to.
struct ImportView: View {
    var store: LibraryStore

    @Environment(\.dismiss) private var dismiss
    @State private var templates: [SheetTemplate] = []
    @State private var templateID: UUID?
    @State private var pictures: [URL] = []
    /// The library to add to, or nil for a new one.
    @State private var libraryID: UUID?
    @State private var newName = ""
    /// What the file picker is being used for. It stays set after the
    /// picker closes, because the picker closes before it reports.
    @State private var picking = Picking.pictures
    @State private var isPicking = false
    @State private var isImporting = false
    @State private var report: String?
    @State private var finished = false

    private enum Picking {
        case template, pictures
    }

    private var template: SheetTemplate? {
        templates.first { $0.id == templateID }
    }

    /// Each picture with the page it is taken to hold.
    private var assignment: [(url: URL, page: Int?)] {
        guard let template else { return pictures.map { ($0, nil) } }
        let pages = SheetTemplate.pages(forFiles: pictures.map(\.lastPathComponent), pageCount: template.pageCount)
        return Array(zip(pictures, pages))
    }

    private var matchingLibraries: [MonsterLibrary] {
        store.libraries.filter { $0.portsPerEdge == template?.portsPerEdge }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if templates.isEmpty {
                        Text("No templates yet. Export one from the Template tab, or open a template file saved beside its pages.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Template", selection: $templateID) {
                            ForEach(templates) { template in
                                Text(template.name).tag(Optional(template.id))
                            }
                        }
                    }
                    if let template {
                        Text(describe(template))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button("Open a template file…") {
                        picking = .template
                        isPicking = true
                    }
                } header: {
                    Text("Template")
                }

                Section {
                    Button(pictures.isEmpty ? "Choose pictures…" : "Choose other pictures…") {
                        picking = .pictures
                        isPicking = true
                    }
                        .disabled(template == nil)
                    ForEach(assignment, id: \.url) { entry in
                        LabeledContent(entry.url.lastPathComponent) {
                            Text(entry.page.map { "Page \($0 + 1)" } ?? "Not used")
                        }
                        .font(.footnote)
                    }
                } header: {
                    Text("Drawn pages")
                } footer: {
                    Text("Export each drawing at the page's size with the template layer and background hidden. A number at the end of a file's name is taken as its page.")
                }

                if template != nil {
                    Section("Library") {
                        Picker("Add to", selection: $libraryID) {
                            ForEach(matchingLibraries) { library in
                                Text(library.name).tag(Optional(library.id))
                            }
                            Text("New library").tag(UUID?.none)
                        }
                        if libraryID == nil {
                            LabeledContent("Name") {
                                TextField("Library", text: $newName)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Import drawings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isImporting {
                        ProgressView()
                    } else {
                        Button("Import") { run() }
                            .disabled(!assignment.contains { $0.page != nil })
                    }
                }
            }
        }
        .onAppear {
            templates = TemplateStore.load().sorted { $0.created > $1.created }
            if templateID == nil { templateID = templates.first?.id }
        }
        .onChange(of: templateID) { _, _ in
            libraryID = matchingLibraries.first?.id
            if newName.isEmpty, let template { newName = template.name }
        }
        .fileImporter(
            isPresented: $isPicking,
            allowedContentTypes: picking == .template ? [.json] : [.png, .image],
            allowsMultipleSelection: picking == .pictures
        ) { result in
            guard case .success(let urls) = result else { return }
            switch picking {
            case .template:
                if let url = urls.first { open(templateAt: url) }
            case .pictures:
                pictures = urls
            }
        }
        .alert("Import", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
            Button("OK") {
                report = nil
                if finished { dismiss() }
            }
        } message: {
            Text(report ?? "")
        }
    }

    private func describe(_ template: SheetTemplate) -> String {
        let tiles = template.tiles.count == 1 ? "1 tile" : "\(template.tiles.count) tiles"
        let pages = template.pageCount == 1 ? "1 page" : "\(template.pageCount) pages"
        let layout = template.layout
        return "\(tiles) on \(pages) of \(layout.pageWidth) × \(layout.pageHeight) pixels, "
            + (template.portsPerEdge == 1 ? "1 port" : "\(template.portsPerEdge) ports") + " an edge."
    }

    private func open(templateAt url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let template = try? decoder.decode(SheetTemplate.self, from: data),
              template.codes.count == template.tiles.count, !template.tiles.isEmpty
        else {
            report = "That file is not a template."
            return
        }
        TemplateStore.add(template)
        templates = TemplateStore.load().sorted { $0.created > $1.created }
        templateID = template.id
    }

    private func run() {
        guard let template else { return }
        let pages = assignment.compactMap { entry in entry.page.map { (url: entry.url, page: $0) } }
        let target = libraryID ?? UUID()
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = store.library(target)?.name ?? (trimmed.isEmpty ? template.name : trimmed)
        isImporting = true
        Task {
            let outcome = await Task.detached {
                SheetImport.run(template: template, pages: pages, library: target)
            }.value
            isImporting = false
            if !outcome.drawings.isEmpty {
                store.add(outcome.drawings, to: target, named: name, portsPerEdge: template.portsPerEdge)
            }
            finished = !outcome.drawings.isEmpty
            report = Self.message(for: outcome, library: name)
        }
    }

    private static func message(for outcome: SheetImport.Outcome, library: String) -> String {
        var parts: [String] = []
        let count = outcome.drawings.count
        parts.append(count == 0 ? "No drawings were found."
            : "Added \(count == 1 ? "1 drawing" : "\(count) drawings") to \(library).")
        if outcome.blank > 0 {
            parts.append(outcome.blank == 1 ? "1 tile was left blank." : "\(outcome.blank) tiles were left blank.")
        }
        if !outcome.opaquePages.isEmpty {
            let list = outcome.opaquePages.map(String.init).joined(separator: ", ")
            parts.append("Page \(list) has no transparent background, so its tiles are solid hexagons. Hide the template layer and the background, then export again.")
        }
        parts.append(contentsOf: outcome.failures)
        return parts.joined(separator: " ")
    }
}
