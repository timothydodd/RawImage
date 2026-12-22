import SwiftUI

struct FileBrowserView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var files = model.files

        VStack(spacing: 8) {
            Button { model.browseCurrentFolder() } label: {
                Label("Browse…", systemImage: "folder")
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .buttonStyle(HoverButtonStyle(fill: Theme.inset))

            HStack {
                TextField("Search files…", text: $files.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Theme.comment)
            }
            .padding(8)
            .background(Theme.inset, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(Theme.selection) }

            if let error = files.error {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.comment)
            }

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 4)], spacing: 4) {
                        ForEach(files.visible, id: \.path) { url in
                            ImageTile(url: url, size: CGSize(width: 80, height: 96),
                                      fill: isCurrent(url) ? Theme.selection : .clear) {
                                model.show(url)
                            }
                        }
                    }
                }
                .onChange(of: model.currentURL) { scrollToCurrent(scroll) }
                .onChange(of: files.visible) { scrollToCurrent(scroll) }
            }
        }
        .padding([.top, .horizontal], 8)
        .background(Theme.background)
    }

    private func isCurrent(_ url: URL) -> Bool {
        url.path == model.currentURL?.path
    }

    private func scrollToCurrent(_ scroll: ScrollViewProxy) {
        if let path = model.currentURL?.path { scroll.scrollTo(path) }
    }
}
