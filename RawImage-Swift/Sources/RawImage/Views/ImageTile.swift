import SwiftUI

/// A thumbnail with its file name. Loads when it first scrolls into view.
struct ImageTile: View {
    let url: URL
    let size: CGSize
    var fill = Color.clear
    let action: () -> Void

    @State private var thumbnail: CGImage?
    @State private var isLoading = true

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: 4))
                    } else if isLoading {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Theme.selection.opacity(0.6))
                            .phaseAnimator([0.4, 1]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 1.2) }
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(Theme.comment)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text(url.lastPathComponent)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(6)
            .frame(width: size.width, height: size.height)
        }
        .buttonStyle(HoverButtonStyle(fill: fill))
        .help(url.lastPathComponent)
        .task(id: url) {
            thumbnail = await ThumbnailLoader.shared.thumbnail(for: url)
            isLoading = false
        }
    }
}
