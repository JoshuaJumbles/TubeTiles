import Foundation
import MonsterKit
import Observation

/// The template being put together: which tiles are possible under the
/// rules, and which of them are chosen for the sheet.
@Observable @MainActor
final class TemplateModel {
    var name = "Sheet 1"
    var portsPerEdge = 2 {
        didSet { if portsPerEdge != oldValue { reload() } }
    }
    /// Whether a tile and its mirror image are drawn separately.
    var countsFlips = false {
        didSet { if countsFlips != oldValue { reload() } }
    }
    var rules = SolidRules()
    /// The tiles picked for the sheet.
    var chosen: Set<SolidCode> = []

    /// Every tile for the port count, before the rules.
    private(set) var all: [SolidCode] = []
    private(set) var isLoading = false
    private var loading: Task<Void, Never>?

    init() {
        reload()
    }

    /// The tiles the rules allow.
    var shown: [SolidCode] { all.filter(rules.allows) }

    /// The chosen tiles in the order they go on the sheet.
    var chosenInOrder: [SolidCode] { all.filter(chosen.contains) }

    /// Chosen tiles the current rules hide.
    var hiddenChoices: Int { chosen.filter { !rules.allows($0) }.count }

    func toggle(_ code: SolidCode) {
        if chosen.remove(code) == nil { chosen.insert(code) }
    }

    func chooseAllShown() {
        chosen.formUnion(shown)
    }

    func template(tileWidth: Int) -> SheetTemplate {
        SheetTemplate(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            portsPerEdge: portsPerEdge,
            layout: SheetLayout(tileWidth: tileWidth),
            codes: chosenInOrder
        )
    }

    private func reload() {
        // A tile's standard placement depends on both settings, so earlier
        // choices no longer name tiles in the list.
        chosen = []
        loading?.cancel()
        isLoading = true
        let ports = portsPerEdge
        let flipping = !countsFlips
        loading = Task {
            let codes = await Task.detached {
                SolidCode.distinct(portsPerEdge: ports, flipping: flipping)
            }.value
            guard !Task.isCancelled else { return }
            all = codes
            isLoading = false
        }
    }
}
