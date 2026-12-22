import RawImageCore
import SwiftUI

/// Full-window picker: a folder tree with image tiles, or recently opened files.
struct BrowseOverlay: View {
    @Environment(AppModel.self) private var model
    @State private var showHistory = false
    @State private var images: [URL] = []
    @State private var history: [URL] = []
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if showHistory {
                    tiles(history, empty: "No recent files")
                } else {
                    HStack(spacing: 8) {
                        folders
                        folderImages
                    }
                }
            }
            .padding(8)
            footer
        }
        .background(Theme.surface, in: .rect(cornerRadius: 8))
        .padding(32)
        .background(Theme.background.opacity(0.88))
        .task(id: model.browseFolder) { await loadImages() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Browse Images").font(.system(size: 16, weight: .semibold))
            Button {
                history = Settings.history
                showHistory.toggle()
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 12))
                    .foregroundStyle(showHistory ? Theme.green : Theme.comment)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .buttonStyle(HoverButtonStyle())
            Spacer()
            IconButton(title: "Close", symbol: "xmark", tint: Theme.comment, size: 11) {
                model.showBrowse = false
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var footer: some View {
        let count = showHistory ? history.count : images.count
        return Text(count == 1 ? "1 image" : "\(count) images")
            .font(.system(size: 11))
            .foregroundStyle(Theme.comment)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Folders")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.comment)
                .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Folder.roots) { FolderRow(folder: $0, depth: 0) }
                }
                .padding([.horizontal, .bottom], 4)
            }
        }
        .frame(width: 230)
        .background(Theme.background)
    }

    private var folderImages: some View {
        VStack(spacing: 0) {
            HStack {
                IconButton(title: "Go Up", symbol: "chevron.up") {
                    model.browseFolder = model.browseFolder?.deletingLastPathComponent()
                }
                .disabled(model.browseFolder == nil || model.browseFolder?.path == "/")
                Text(model.browseFolder?.path ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.comment)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(8)
            .background(Theme.background)
            tiles(images, empty: error
                ?? (model.browseFolder == nil ? "Select a folder to view images" : "No images in this folder"))
        }
    }

    private func tiles(_ urls: [URL], empty: String) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(urls, id: \.path) { url in
                    ImageTile(url: url, size: CGSize(width: 120, height: 140), fill: Theme.inset) {
                        model.open(url)
                    }
                }
            }
            .padding(8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if urls.isEmpty {
                Text(empty).font(.system(size: 13)).foregroundStyle(Theme.comment).padding()
            }
        }
        .background(Theme.background)
    }

    private func loadImages() async {
        images = []
        error = nil
        guard let folder = model.browseFolder else { return }
        let result = await Task.detached { Result { try ImageLoader.images(in: folder) } }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let urls): images = urls
        case .failure(let failure): error = failure.localizedDescription
        }
    }
}

private struct Folder: Identifiable {
    let url: URL
    let name: String
    var id: String { name + url.path }

    static var roots: [Folder] {
        let manager = FileManager.default
        let home = manager.homeDirectoryForCurrentUser
        let volumes = manager.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
        return [
            Folder(url: home, name: "Home"),
            Folder(url: home.appending(path: "Pictures"), name: "Pictures"),
            Folder(url: home.appending(path: "Desktop"), name: "Desktop"),
        ] + volumes.map { Folder(url: $0, name: manager.displayName(atPath: $0.path)) }
    }

    /// Visible subfolders; unreadable folders simply appear empty.
    func children() -> [Folder] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let contents = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
        return (contents ?? [])
            .filter {
                let values = try? $0.resourceValues(forKeys: Set(keys))
                return values?.isDirectory == true && values?.isPackage != true
            }
            .map { Folder(url: $0, name: $0.lastPathComponent) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Reads its subfolders only when expanded, so slow or protected folders aren't touched early.
private struct FolderRow: View {
    @Environment(AppModel.self) private var model
    let folder: Folder
    let depth: Int

    @State private var isExpanded = false
    @State private var children: [Folder]?

    var body: some View {
        HStack(spacing: 4) {
            Button { isExpanded.toggle() } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(Theme.comment)
                    .frame(width: 16, height: 24)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .opacity(children?.isEmpty == true ? 0 : 1)
            .accessibilityLabel(isExpanded ? "Collapse \(folder.name)" : "Expand \(folder.name)")

            Button {
                model.browseFolder = folder.url
                isExpanded = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill").foregroundStyle(Theme.orange)
                    Text(folder.name).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 12))
                .frame(height: 24)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(depth) * 14)
        .background(model.browseFolder?.path == folder.url.path ? Theme.selection : .clear, in: .rect(cornerRadius: 4))
        .task(id: isExpanded) {
            guard isExpanded else { return }
            let folder = folder
            children = await Task.detached { folder.children() }.value
        }

        if isExpanded {
            ForEach(children ?? []) { FolderRow(folder: $0, depth: depth + 1) }
        }
    }
}
