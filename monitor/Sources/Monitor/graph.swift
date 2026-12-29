import AppKit
import Charts
import SwiftUI

private struct Band {
    let name: String
    let color: Color
    var base: [Int] = []
    let edge: [Int]
}

private struct UsageChart: View {
    var bands: [Band] = []
    var range = 0...100
    var centred = false

    var body: some View {
        Chart {
            ForEach(bands, id: \.name) { band in
                ForEach(band.edge.indices, id: \.self) { index in
                    let position = GraphView.samples - band.edge.count + index
                    let base = index < band.base.count ? band.base[index] : 0
                    AreaMark(
                        x: .value("Sample", position), yStart: .value("Base", base),
                        yEnd: .value("Value", band.edge[index]), series: .value("Area", band.name)
                    )
                    .foregroundStyle(band.color.opacity(0.3))
                    LineMark(
                        x: .value("Sample", position), y: .value("Value", band.edge[index]),
                        series: .value("Line", band.name)
                    )
                    .foregroundStyle(band.color)
                }
            }
            if centred {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartXScale(domain: 0...(GraphView.samples - 1))
        .chartYScale(domain: range)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

final class GraphView: NSView {
    static let samples = 60
    private let hosting = NSHostingView(rootView: UsageChart())

    init(_ label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 60))
        hosting.sizingOptions = []
        hosting.frame = bounds
        addSubview(hosting)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ values: [Int], lower: [Int] = []) {
        var bands = [Band(name: "upper", color: .blue, base: lower, edge: values)]
        if !lower.isEmpty { bands.append(Band(name: "lower", color: .red, edge: lower)) }
        hosting.rootView = UsageChart(bands: bands)
    }

    func show(up: [Int], down: [Int]) {
        let peak = Calculations.graphPeak(up, down)
        let bands = [
            Band(name: "up", color: .red, edge: up),
            Band(name: "down", color: .blue, edge: down.map { -$0 }),
        ]
        hosting.rootView = UsageChart(bands: bands, range: -peak...peak, centred: true)
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem()
        item.view = self
        return item
    }
}
