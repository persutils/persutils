import SwiftUI

struct MissingSections: View {
    let gaps: Gaps
    let review: Review

    var body: some View {
        if !gaps.missing.isEmpty {
            Section {
                ForEach(gaps.missing, id: \.self) { gap in
                    GapRow(gap: gap, action: "Hide") { review.hide(gap) }
                }
            } header: {
                Text("Missing")
            } footer: {
                Text("These fall between episodes you have. Hidden episodes also stay out of Available.")
            }
        }
        if !gaps.hidden.isEmpty {
            Section("Hidden or Deleted") {
                ForEach(gaps.hidden, id: \.self) { gap in
                    GapRow(gap: gap, action: "Show Again") { review.showAgain(gap) }
                }
            }
        }
    }
}

private struct GapRow: View {
    let gap: Gap
    let action: String
    let perform: @MainActor () -> Void

    var body: some View {
        HStack {
            Text(gap.title).fontWeight(.medium)
            Spacer()
            Button(action, action: perform)
                .accessibilityLabel("\(action) \(gap.title)")
        }
    }
}
