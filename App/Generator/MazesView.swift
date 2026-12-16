import SwiftUI
import TubeKit

/// The saved mazes: save the one being worked on, and open, rename or delete
/// earlier ones. Select picks out several to export as drawings at once.
struct MazesView: View {
    var model: GeneratorModel
    var archive: MazeArchive

    @Environment(\.dismiss) private var dismiss
    @State private var renaming: SavedMaze?
    @State private var newName = ""
    @State private var deleting: SavedMaze?
    @State private var opening: SavedMaze?

    @State private var isSelecting = false
    @State private var selection: Set<UUID> = []
    @State private var exportsColours = false
    @State private var picksFolder = false
    @State private var isExporting = false
    @State private var exportReport: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Selecting is about the saved mazes alone.
                    if !isSelecting { current }

                    if !archive.isReady {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Loading saved mazes…").foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                    } else if archive.mazes.isEmpty {
                        Text("Saved mazes appear here.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                    } else {
                        Text("Saved").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 14)], spacing: 14) {
                            ForEach(archive.mazes) { saved in
                                card(for: saved)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(TilePalette.paper.ignoresSafeArea())
            .navigationTitle(isSelecting ? "\(selection.count) selected" : "Mazes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isSelecting {
                        let hasAll = selection.count == archive.mazes.count
                        Button(hasAll ? "Select none" : "Select all") {
                            selection = hasAll ? [] : Set(archive.mazes.map(\.id))
                        }
                    } else if !archive.mazes.isEmpty {
                        Button("Select") { isSelecting = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSelecting {
                        Button("Cancel") { stopSelecting() }
                    } else {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting { exportBar }
            }
            .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
                if case let .success(folder) = result { export(to: folder) }
            }
            .alert("Export", isPresented: Binding(get: { exportReport != nil }, set: { if !$0 { exportReport = nil } })) {
                Button("OK") { exportReport = nil }
            } message: {
                Text(exportReport ?? "")
            }
            .alert("Rename maze", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Rename") {
                    if let renaming { try? archive.rename(id: renaming.id, to: newName) }
                    renaming = nil
                }
            }
        }
    }

    private func stopSelecting() {
        isSelecting = false
        selection = []
    }

    /// The button that exports the selected mazes, along the bottom while
    /// selecting.
    private var exportBar: some View {
        let count = selection.count
        // A menu, not a dialog: a folder picker asked for while a dialog is
        // still closing never opens.
        return Menu {
            Section("One file per maze, named after it. A file of the same name in the folder you choose is replaced.") {
                Button {
                    exportsColours = false
                    picksFolder = true
                } label: {
                    Label("Plain", systemImage: "circle")
                }
                Button {
                    exportsColours = true
                    picksFolder = true
                } label: {
                    Label("With path colours", systemImage: "paintpalette")
                }
            }
        } label: {
            Group {
                if isExporting {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Exporting…")
                    }
                } else {
                    Label(
                        count == 0 ? "Export drawings" : count == 1 ? "Export 1 drawing" : "Export \(count) drawings",
                        systemImage: "square.and.arrow.up"
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(count == 0 || isExporting)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func export(to folder: URL) {
        let chosen = archive.mazes.filter { selection.contains($0.id) }
        let colours = exportsColours
        isExporting = true
        Task {
            // Drawing a couple of hundred mazes takes a moment.
            let outcome = await Task.detached { MazeExport.write(chosen, to: folder, colours: colours) }.value
            isExporting = false
            let wrote = outcome.written == 1 ? "1 drawing" : "\(outcome.written) drawings"
            if outcome.failed.isEmpty {
                exportReport = "Saved \(wrote)."
                stopSelecting()
            } else {
                let missed = outcome.failed.count == 1 ? "1 maze" : "\(outcome.failed.count) mazes"
                exportReport = "Saved \(wrote). \(missed) could not be written: \(outcome.firstError ?? "unknown error")"
            }
        }
    }

    /// The maze on the generator right now, and what can be done with it.
    private var current: some View {
        let saved = archive.maze(id: model.documentID)
        let isEmpty = model.maze.cells.isEmpty
        // Came from a saved maze that has not loaded yet.
        let isWaiting = !archive.isReady && model.documentID != nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                MazeThumbnail(maze: model.maze)
                    .frame(width: 96)
                VStack(alignment: .leading, spacing: 3) {
                    Text(saved?.name ?? (isWaiting ? "Loading…" : "Not saved yet")).font(.headline)
                    Text(status(saved: saved, isEmpty: isEmpty))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button { model.save() } label: {
                    Label(saved == nil ? "Save" : "Save changes", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!archive.isReady || isEmpty || (saved != nil && !model.hasUnsavedChanges))

                if saved != nil {
                    Button { model.saveAsNew() } label: {
                        Label("Save as new", systemImage: "plus.square.on.square").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isEmpty)
                }
            }

            Button {
                model.startNewMaze()
                dismiss()
            } label: {
                Label("Start a new maze", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isEmpty && saved == nil)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(TilePalette.face))
    }

    private func status(saved: SavedMaze?, isEmpty: Bool) -> String {
        if isEmpty { return "Nothing on the generator yet." }
        if !archive.isReady { return "You can save once the saved mazes have loaded." }
        if saved == nil { return "\(model.maze.cells.count) tiles. It will still be here next time, but saving keeps it for good." }
        return model.hasUnsavedChanges ? "Changed since it was saved." : "Saved."
    }

    private func card(for saved: SavedMaze) -> some View {
        let isCurrent = saved.id == model.documentID
        let isSelected = selection.contains(saved.id)
        return Button {
            if isSelecting {
                if isSelected { selection.remove(saved.id) } else { selection.insert(saved.id) }
            } else if model.hasUnsavedChanges && !model.maze.cells.isEmpty && !isCurrent {
                opening = saved
            } else {
                model.open(saved)
                dismiss()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                MazeThumbnail(maze: saved.maze)
                Text(saved.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(saved.maze.cells.count) tiles · \(saved.modified.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(TilePalette.face))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke((isSelecting ? isSelected : isCurrent) ? Color.accentColor : .clear, lineWidth: 2)
            )
            .overlay(alignment: .topTrailing) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .background(Circle().fill(TilePalette.face).padding(2))
                        .padding(8)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                newName = saved.name
                renaming = saved
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive) { deleting = saved } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        // Attached to the card so each prompt appears beside it.
        .confirmationDialog(
            "Delete \u{201C}\(saved.name)\u{201D}?",
            isPresented: Binding(get: { deleting?.id == saved.id }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                model.delete(saved)
                deleting = nil
            }
        } message: {
            Text("The saved maze will be removed. This cannot be undone.")
        }
        .confirmationDialog(
            "Open \u{201C}\(saved.name)\u{201D}?",
            isPresented: Binding(get: { opening?.id == saved.id }, set: { if !$0 { opening = nil } }),
            titleVisibility: .visible
        ) {
            Button("Open and discard changes", role: .destructive) {
                model.open(saved)
                opening = nil
                dismiss()
            }
        } message: {
            Text("The maze on the generator has changes that are not saved.")
        }
        .accessibilityLabel("\(saved.name), \(saved.maze.cells.count) tiles")
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
    }
}
