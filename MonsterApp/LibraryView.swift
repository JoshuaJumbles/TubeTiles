import MonsterKit
import SwiftUI

/// The drawn tiles: one cell per tile, showing its first drawing and how
/// many it has.
struct LibraryView: View {
    var store: LibraryStore

    @State private var isImporting = false
    @State private var opened: SolidCode?
    @State private var confirmsDelete = false

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 150), spacing: 10)]

    var body: some View {
        NavigationStack {
            Group {
                if let library = store.current {
                    tiles(of: library)
                } else {
                    ContentUnavailableView {
                        Label("No drawings yet", systemImage: "square.grid.2x2")
                    } description: {
                        Text("Export a template, draw on it, then bring the drawn pages in here.")
                    } actions: {
                        Button("Import drawings") { isImporting = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MonsterPalette.paper.ignoresSafeArea())
            .navigationTitle(store.current?.name ?? "Library")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let library = store.current {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Picker("Library", selection: Binding(
                                get: { library.id }, set: { store.currentID = $0 }
                            )) {
                                ForEach(store.libraries) { Text($0.name).tag($0.id) }
                            }
                            Button("Delete this library…", role: .destructive) { confirmsDelete = true }
                        } label: {
                            Label("Libraries", systemImage: "books.vertical")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Import") { isImporting = true }
                    }
                }
            }
        }
        .sheet(isPresented: $isImporting) {
            ImportView(store: store)
        }
        .sheet(item: Binding(
            get: { opened.flatMap { code in store.current?.groups.first { $0.code == code } } },
            set: { opened = $0?.code }
        )) { group in
            if let library = store.current {
                DrawingsView(store: store, library: library.id, group: group)
            }
        }
        .confirmationDialog(
            "Delete \(store.current?.name ?? "this library") and all its drawings?",
            isPresented: $confirmsDelete, titleVisibility: .visible
        ) {
            Button("Delete library", role: .destructive) {
                if let id = store.current?.id { store.removeLibrary(id) }
            }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func tiles(of library: MonsterLibrary) -> some View {
        let groups = library.groups
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(summary(of: library, tiles: groups.count))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(groups) { group in
                        Button { opened = group.code } label: {
                            TileCell(library: library.id, group: group)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    private func summary(of library: MonsterLibrary, tiles: Int) -> String {
        let drawings = library.drawings.count
        return (tiles == 1 ? "1 tile" : "\(tiles) tiles") + " · "
            + (drawings == 1 ? "1 drawing" : "\(drawings) drawings") + " · "
            + (library.portsPerEdge == 1 ? "1 port" : "\(library.portsPerEdge) ports")
    }
}

/// One tile in the library: its first drawing, and a count when it has more.
private struct TileCell: View {
    var library: UUID
    var group: MonsterLibrary.Group

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let first = group.drawings.first {
                DrawingView(library: library, drawing: first)
                    .padding(4)
            }
            if group.drawings.count > 1 {
                Text("\(group.drawings.count)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Color.accentColor))
                    .padding(6)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(MonsterPalette.face))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tile \(group.code.description), \(group.drawings.count) drawings")
    }
}

/// Every drawing of one tile, with its rim diagram.
private struct DrawingsView: View {
    var store: LibraryStore
    var library: UUID
    var group: MonsterLibrary.Group

    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.adaptive(minimum: 140, maximum: 220), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        SolidGuideView(code: group.code)
                            .frame(width: 72)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.code.description)
                                .font(.subheadline.monospaced())
                            Text(group.drawings.count == 1 ? "1 drawing" : "\(group.drawings.count) drawings")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(group.drawings) { drawing in
                            VStack(spacing: 6) {
                                DrawingView(library: library, drawing: drawing, pixels: 640)
                                    .padding(6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(MonsterPalette.face)
                                    )
                                HStack {
                                    Text(drawing.sheet)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Button(role: .destructive) {
                                        store.remove(drawing, from: library)
                                        if group.drawings.count == 1 { dismiss() }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .accessibilityLabel("Delete drawing")
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(MonsterPalette.paper.ignoresSafeArea())
            .navigationTitle("Drawings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
