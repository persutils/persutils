import SwiftUI

struct ReviewView: View {
    @Bindable var review: Review

    var body: some View {
        content
            .frame(minWidth: 560, minHeight: 320)
            .sheet(item: $review.picker) { picker in
                PickerView(picker: picker, confirm: review.confirmShow)
            }
    }

    @ViewBuilder private var content: some View {
        if let tidy = review.tidy {
            let gaps = review.gaps
            if review.count == 0, review.result == nil, gaps.isEmpty, review.owned != nil {
                ContentUnavailableView(
                    "No Files to Review", systemImage: "checkmark.circle",
                    description: Text("Finished downloads appear here."))
            } else {
                list(tidy, gaps)
            }
        } else {
            ContentUnavailableView(
                "TV Folder Can’t Be Read", systemImage: "folder.badge.questionmark",
                description: Text("Choose the folder again from the Aired menu."))
        }
    }

    private func list(_ tidy: Tidy, _ gaps: Gaps) -> some View {
        Form {
            if let result = review.result {
                Text(result)
            }
            if let lookup = review.lookup {
                Text(lookup).foregroundStyle(.secondary)
            }
            if !tidy.episodes.isEmpty {
                Section {
                    ForEach(tidy.episodes, id: \.self) { move in
                        ReadyRow(tidy: tidy, move: move, review: review)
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
            if review.owned == nil {
                Text("Missing episodes weren’t checked, because part of the TV folder can’t be read.")
            }
            MissingSections(gaps: gaps, review: review)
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
                    if let duplicate = stay.duplicate {
                        DuplicateRow(tidy: tidy, duplicate: duplicate, review: review)
                    } else {
                        StayingRow(tidy: tidy, stay: stay, review: review)
                    }
                }
            }
        }
    }
}

private struct ReadyRow: View {
    let tidy: Tidy
    let move: Tidy.Move
    let review: Review

    var body: some View {
        let title = Tidy.title(move.destination)
        HStack {
            if let show = move.show {
                Poster(show: show, width: 60, pictures: review.pictures)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                PathLine(label: "Before", path: tidy.path(move.source))
                PathLine(label: "After", path: tidy.path(move.destination))
                if let folder = move.newFolder {
                    PathLine(label: "New", path: "Creates the show folder “\(folder)”.")
                }
            }
            Spacer()
            Button("Change Show…") { review.chooseShow(for: move.source) }
                .disabled(review.isFiling)
                .accessibilityLabel("Change Show for \(title)…")
            Button("File") { review.file([move]) }
                .disabled(review.isFiling)
                .accessibilityLabel("File \(title)")
        }
    }
}

private struct StayingRow: View {
    let tidy: Tidy
    let stay: Tidy.Stay
    let review: Review

    var body: some View {
        let title = Tidy.title(stay.file)
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.medium)
                Text(stay.reason.explanation).foregroundStyle(.secondary)
                PathLine(label: "Now", path: tidy.path(stay.file))
            }
            Spacer()
            if stay.reason == .noShowFolder {
                Button("Choose Show…") { review.chooseShow(for: stay.file) }
                    .disabled(review.isFiling)
                    .accessibilityLabel("Choose Show for \(title)…")
            }
        }
    }
}

struct PathLine: View {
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
