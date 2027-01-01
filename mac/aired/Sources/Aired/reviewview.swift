import SwiftUI

struct ReviewView: View {
    let review: Review

    var body: some View {
        content.frame(minWidth: 560, minHeight: 320)
    }

    @ViewBuilder private var content: some View {
        if let tidy = review.tidy {
            if review.count == 0, review.result == nil {
                ContentUnavailableView(
                    "No Files to Review", systemImage: "checkmark.circle",
                    description: Text("Finished downloads appear here."))
            } else {
                list(tidy)
            }
        } else {
            ContentUnavailableView(
                "TV Folder Can’t Be Read", systemImage: "folder.badge.questionmark",
                description: Text("Choose the folder again from the Aired menu."))
        }
    }

    private func list(_ tidy: Tidy) -> some View {
        Form {
            if let result = review.result {
                Text(result)
            }
            if !tidy.episodes.isEmpty {
                Section {
                    ForEach(tidy.episodes, id: \.self) { move in
                        ReadyRow(tidy: tidy, move: move, isDisabled: review.isFiling) { review.file([move]) }
                    }
                } header: {
                    HStack {
                        Text("Ready to File")
                        Spacer()
                        if tidy.episodes.count > 1 {
                            Button("File All") { review.file(tidy.episodes) }
                                .buttonStyle(.borderedProminent)
                                .disabled(review.isFiling)
                        }
                    }
                } footer: {
                    Text("Filing moves and renames a file. You can’t undo it.")
                }
            }
            staying(tidy, title: "Can’t Be Filed Yet") { $0.reason != .changing }
            staying(tidy, title: "Waiting") { $0.reason == .changing }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private func staying(
        _ tidy: Tidy, title: String, where isIncluded: (Tidy.Stay) -> Bool
    ) -> some View {
        let files = tidy.staying.filter(isIncluded)
        if !files.isEmpty {
            Section(title) {
                ForEach(files, id: \.self) { stay in
                    StayingRow(title: Tidy.title(stay.file), path: tidy.path(stay.file), reason: stay.reason.explanation)
                }
            }
        }
    }
}

private struct ReadyRow: View {
    let tidy: Tidy
    let move: Tidy.Move
    let isDisabled: Bool
    let file: @MainActor () -> Void

    var body: some View {
        let title = Tidy.title(move.destination)
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                PathLine(label: "Before", path: tidy.path(move.source))
                PathLine(label: "After", path: tidy.path(move.destination))
            }
            Spacer()
            Button("File", action: file)
                .disabled(isDisabled)
                .accessibilityLabel("File \(title)")
        }
    }
}

private struct StayingRow: View {
    let title: String
    let path: String
    let reason: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.medium)
            Text(reason).foregroundStyle(.secondary)
            PathLine(label: "Now", path: path)
        }
    }
}

private struct PathLine: View {
    let label: String
    let path: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            Text(path)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .font(.callout)
    }
}

private extension Tidy.Reason {
    var explanation: String {
        switch self {
        case .unclearName: "The show or episode isn’t clear from the file name."
        case .noShowFolder: "No show folder matches, or more than one does."
        case .changing: "Still copying. You can file it when it finishes."
        case .duplicate: "You already have this episode."
        }
    }
}
