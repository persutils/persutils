import AppKit
import Charts
import SwiftUI

private struct UsageChart: View {
    let values: [Int]
    let samples: Int

    var body: some View {
        Chart {
            ForEach(values.indices, id: \.self) { index in
                let position = samples - values.count + index
                AreaMark(x: .value("Sample", position), y: .value("Percent", values[index]))
                    .foregroundStyle(Color.blue.opacity(0.3))
                LineMark(x: .value("Sample", position), y: .value("Percent", values[index]))
                    .foregroundStyle(Color.blue)
            }
        }
        .chartXScale(domain: 0...(samples - 1))
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }
}

final class GraphView: NSView {
    static let samples = 60
    private let hosting = NSHostingView(rootView: UsageChart(values: [], samples: GraphView.samples))

    init(_ label: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 60))
        hosting.sizingOptions = []
        hosting.frame = bounds
        addSubview(hosting)
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ values: [Int]) {
        hosting.rootView = UsageChart(values: values, samples: GraphView.samples)
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem()
        item.view = self
        return item
    }
}
