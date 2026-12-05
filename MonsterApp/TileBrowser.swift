import MonsterKit
import SwiftUI

/// Every tile there is for a port count, as rim diagrams. This is the pool
/// a template sheet will be picked from.
struct TileBrowser: View {
    @State private var portsPerEdge = 2
    @State private var countsFlips = false
    @State private var codes: [SolidCode] = []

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
                        ForEach(codes, id: \.self) { code in
                            SolidGuideView(code: code)
                        }
                    }
                }
                .padding(16)
            }
            .background(MonsterPalette.paper.ignoresSafeArea())
            .navigationTitle("Possible tiles")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task(id: Query(portsPerEdge: portsPerEdge, countsFlips: countsFlips)) {
            let ports = portsPerEdge
            let flipping = !countsFlips
            codes = await Task.detached {
                SolidCode.distinct(portsPerEdge: ports, flipping: flipping)
            }.value
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            LabeledContent("Ports on an edge") {
                Picker("Ports on an edge", selection: $portsPerEdge) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)
            }
            .padding(.vertical, 8)
            Divider()
            Toggle("Count a flipped tile as another tile", isOn: $countsFlips)
                .padding(.vertical, 8)
        }
        .padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(MonsterPalette.face))
    }

    private var summary: String {
        let count = codes.count.formatted()
        return countsFlips
            ? "\(count) tiles, turning each to fit."
            : "\(count) tiles, turning and flipping each to fit."
    }

    private struct Query: Hashable {
        var portsPerEdge: Int
        var countsFlips: Bool
    }
}
