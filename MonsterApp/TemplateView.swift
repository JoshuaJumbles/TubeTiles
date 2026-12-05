import MonsterKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a template sheet is put together: set the rules, pick tiles from
/// the ones they allow, and export pages to draw on.
struct TemplateView: View {
    @Bindable var model: TemplateModel

    @State private var tileWidth = 1024
    @State private var picksFolder = false
    @State private var isExporting = false
    @State private var report: String?

    private let columns = [GridItem(.adaptive(minimum: 76, maximum: 120), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    controls
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(model.shown, id: \.self) { code in
                            Button { model.toggle(code) } label: {
                                TileChoice(code: code, isChosen: model.chosen.contains(code))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(model.chosen.contains(code) ? .isSelected : [])
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(MonsterPalette.paper.ignoresSafeArea())
            .navigationTitle("Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Choose all") { model.chooseAllShown() }
                        .disabled(model.shown.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear") { model.chosen = [] }
                        .disabled(model.chosen.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !model.chosen.isEmpty { exportBar }
            }
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { export(to: folder) }
        }
        .alert("Template", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
            Button("OK") { report = nil }
        } message: {
            Text(report ?? "")
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            LabeledContent("Name") {
                TextField("Sheet", text: $model.name)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
            }
            .padding(.vertical, 10)
            Divider()
            LabeledContent("Ports on an edge") {
                Picker("Ports on an edge", selection: $model.portsPerEdge) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)
            }
            .padding(.vertical, 8)
            Divider()
            Stepper(value: $model.rules.maxLimbs, in: 0...6) {
                Text(limit(model.rules.maxLimbs, one: "limb", many: "limbs"))
            }
            .padding(.vertical, 6)
            Divider()
            Stepper(value: $model.rules.maxNotches, in: 0...6) {
                Text(limit(model.rules.maxNotches, one: "notch", many: "notches"))
            }
            .padding(.vertical, 6)
            Divider()
            Toggle("Draw flipped tiles separately", isOn: $model.countsFlips)
                .padding(.vertical, 8)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(MonsterPalette.face))
    }

    private func limit(_ value: Int, one: String, many: String) -> String {
        switch value {
        case 0: "No \(many)"
        case 1: "Up to 1 \(one) a tile"
        default: "Up to \(value) \(many) a tile"
        }
    }

    private var summary: String {
        if model.isLoading { return "Working out the tiles…" }
        let shown = model.shown.count
        var text = shown == 1 ? "1 tile fits these rules" : "\(shown.formatted()) tiles fit these rules"
        text += " of \(model.all.count.formatted()). Tap the ones to draw."
        let hidden = model.hiddenChoices
        if hidden > 0 {
            text += hidden == 1 ? " 1 chosen tile is hidden by the rules." : " \(hidden) chosen tiles are hidden by the rules."
        }
        return text
    }

    private var exportBar: some View {
        let count = model.chosen.count
        let pages = SheetLayout().pageCount(for: count)
        return Menu {
            Section("Width of a tile. Bigger pages take more memory in a drawing app.") {
                ForEach([512, 768, 1024, 1536], id: \.self) { width in
                    Button(String(width) + " pixels") {
                        tileWidth = width
                        picksFolder = true
                    }
                }
            }
        } label: {
            Group {
                if isExporting {
                    ProgressView()
                } else {
                    Text("Export \(count == 1 ? "1 tile" : "\(count) tiles") on \(pages == 1 ? "1 page" : "\(pages) pages")")
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(.white)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.accentColor))
        }
        .disabled(isExporting)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func export(to folder: URL) {
        let template = model.template(tileWidth: tileWidth)
        isExporting = true
        Task {
            let outcome = await Task.detached { TemplateExport.write(template, to: folder) }.value
            isExporting = false
            if let error = outcome.error {
                report = "The template could not be saved. \(error)"
            } else {
                TemplateStore.add(template)
                let layout = template.layout
                report = "Saved \(outcome.pages == 1 ? "1 page" : "\(outcome.pages) pages") of "
                    + "\(layout.pageWidth) × \(layout.pageHeight) pixels. "
                    + "Draw on a layer above the page and hide the page before exporting your drawing."
            }
        }
    }
}

/// One tile in the list, marked when it is chosen for the sheet.
private struct TileChoice: View {
    var code: SolidCode
    var isChosen: Bool

    var body: some View {
        SolidGuideView(code: code, outlineWidth: isChosen ? 2.5 : 1, outlineColour: isChosen ? Color.accentColor : nil)
            .overlay(alignment: .center) {
                if isChosen {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                }
            }
            .contentShape(Rectangle())
    }
}
