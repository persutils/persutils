import AppKit
import SwiftUI

struct Poster: View {
    let show: Show
    let width: CGFloat
    let pictures: Pictures

    var body: some View {
        ZStack {
            if let data = pictures.picture(of: show), let picture = NSImage(data: data) {
                Image(nsImage: picture).resizable().interpolation(.high).scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: "tv").foregroundStyle(.secondary)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(.rect(cornerRadius: 4))
        .accessibilityHidden(true)
        .task(id: show) { await pictures.load(show) }
    }
}
