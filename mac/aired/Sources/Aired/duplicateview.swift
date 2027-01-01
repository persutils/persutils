import AppKit
import SwiftUI

struct DuplicateRow: View {
    let tidy: Tidy
    let duplicate: Tidy.Duplicate
    let review: Review

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Tidy.title(duplicate.destination)).fontWeight(.medium)
                    Text("You have \(duplicate.copies.count) files for this episode.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Change Show…") { review.chooseShow(for: duplicate.file.file) }
                    .disabled(review.isFiling)
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(duplicate.copies.map(\.file))
                }
            }
            ForEach(duplicate.copies, id: \.self) { copy in
                CopyRow(tidy: tidy, copy: copy, duplicate: duplicate, review: review)
            }
        }
    }
}

private struct CopyRow: View {
    let tidy: Tidy
    let copy: Tidy.Copy
    let duplicate: Tidy.Duplicate
    let review: Review

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                PathLine(label: "Now", path: tidy.path(copy.file))
                PathLine(label: "Details", path: copy.details)
                if let rival = duplicate.rival(of: copy) {
                    PathLine(label: "After", path: after(rival))
                } else {
                    PathLine(label: "After", path: "Can’t replace the others, because the files hold different episodes.")
                }
            }
            Spacer()
            if duplicate.rival(of: copy) != nil {
                Button("Keep This File") { review.keep(copy, of: duplicate) }
                    .disabled(review.isFiling)
                    .accessibilityLabel("Keep \(copy.file.lastPathComponent)")
            }
        }
    }

    private func after(_ rival: Tidy.Copy) -> String {
        let place = copy == duplicate.file ? tidy.path(duplicate.destination) : "Stays where it is"
        return "\(place). “\(rival.file.lastPathComponent)” goes to the Trash."
    }
}
