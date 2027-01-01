import AppKit
import SwiftUI

struct PickerView: View {
    @Bindable var picker: ShowPicker
    let confirm: @MainActor () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which show is “\(picker.file)”?").font(.headline)
            SearchField(text: picker.query, prompt: "Search TMDB") { text in
                Task { await picker.search(for: text) }
            }
            List(selection: $picker.choice) {
                Section("TMDB") {
                    if let status = picker.status {
                        Text(status).foregroundStyle(.secondary)
                    }
                    ForEach(picker.found, id: \.self) { show in
                        ShowRow(show: show, pictures: picker.pictures).tag(ShowPicker.Choice.show(show))
                    }
                }
                if !picker.folders.isEmpty {
                    Section("Show Folders") {
                        ForEach(picker.folders, id: \.self) { folder in
                            Text(folder).tag(ShowPicker.Choice.folder(folder))
                        }
                    }
                }
            }
            outcome
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(picker.newFolder == nil ? "Choose" : "Create Folder", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .disabled(picker.choice == nil || picker.isCreating)
            }
        }
        .padding(20)
        .frame(width: 520, height: 580)
    }

    private var outcome: some View {
        HStack {
            if case .show(let show) = picker.choice {
                Poster(show: show, width: 60, pictures: picker.pictures)
            }
            outcomeText
        }
    }

    @ViewBuilder private var outcomeText: some View {
        if let folder = picker.newFolder {
            Text("New folder: \(folder)")
        } else if let folder = picker.chosenFolder {
            Text("Folder: \(folder)")
        } else {
            Text("Choosing a show doesn’t move the file.").foregroundStyle(.secondary)
        }
    }
}

private struct ShowRow: View {
    let show: Show
    let pictures: Pictures

    var body: some View {
        HStack {
            Poster(show: show, width: 40, pictures: pictures)
            VStack(alignment: .leading) {
                Text(show.name)
                Text(show.year ?? "Year unknown").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if let page = show.page {
                Link("View on TMDB", destination: page)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("View \(show.title) on TMDB")
            }
        }
    }
}

private struct SearchField: NSViewRepresentable {
    let text: String
    let prompt: String
    let search: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(search)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField(string: text)
        field.placeholderString = prompt
        field.sendsWholeSearchString = true
        field.target = context.coordinator
        field.action = #selector(Coordinator.send)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {}

    @MainActor final class Coordinator: NSObject {
        private let search: @MainActor (String) -> Void

        init(_ search: @escaping @MainActor (String) -> Void) {
            self.search = search
        }

        @objc func send(_ field: NSSearchField) {
            search(field.stringValue)
        }
    }
}
