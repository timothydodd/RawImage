import AppKit
import Observation
import RawImageCore
import UniformTypeIdentifiers

enum FilterMode: String, CaseIterable, Identifiable {
    case auto, high, nearest

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Auto Quality"
        case .high: "High Quality"
        case .nearest: "Nearest Neighbor"
        }
    }
}

@MainActor @Observable
final class AppModel {
    var viewport = Viewport()
    let files = FileList()
    let inspector = PixelInspector()

    private(set) var currentURL: URL?
    private(set) var image: DecodedImage?
    private(set) var isLoading = false
    private(set) var loadError: String?

    var showBrowse = false
    var browseFolder: URL?
    var isFullScreen = false

    var showFileBrowser = Settings.showFileBrowser {
        didSet { Settings.showFileBrowser = showFileBrowser }
    }
    var showInfoPanel = Settings.showInfoPanel {
        didSet { Settings.showInfoPanel = showInfoPanel }
    }
    var filterMode = Settings.filterMode {
        didSet { Settings.filterMode = filterMode }
    }

    /// Opens a file along with its folder, or just lists a folder.
    func open(_ url: URL) {
        showBrowse = false
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if exists, isDirectory.boolValue {
            files.load(folder: url)
        } else {
            show(url)
            files.load(folder: url.deletingLastPathComponent())
        }
    }

    /// Shows a file without touching the file list.
    func show(_ url: URL) {
        guard url != currentURL || loadError != nil else { return }
        currentURL = url
        isLoading = true
        loadError = nil

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try ImageLoader.load(url) }
            }.value
            // The user may have moved on while this was decoding.
            guard url == currentURL else { return }
            isLoading = false

            switch result {
            case .success(let image):
                self.image = image
                viewport.showImage(size: CGSize(width: image.width, height: image.height))
                Settings.addToHistory(url)
            case .failure(let error):
                image = nil
                viewport.showImage(size: .zero)
                loadError = error.localizedDescription
            }
        }
    }

    func showAdjacentImage(_ step: Int) {
        if let url = files.neighbor(of: currentURL, step: step) { show(url) }
    }

    func browseCurrentFolder() {
        browseFolder = files.folder ?? browseFolder
        showBrowse = true
    }

    func revealInFinder() {
        if let currentURL { NSWorkspace.shared.activateFileViewerSelecting([currentURL]) }
    }

    func export() {
        guard let image, let currentURL else { return }
        let panel = NSSavePanel()
        panel.title = "Export Image"
        panel.allowedContentTypes = ImageExporter.contentTypes
        panel.showsContentTypes = true
        panel.currentContentType = .png
        panel.nameFieldStringValue = currentURL.deletingPathExtension().lastPathComponent

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let type = UTType(filenameExtension: url.pathExtension)
            .flatMap { ImageExporter.contentTypes.contains($0) ? $0 : nil } ?? .png

        Task {
            let result = await Task.detached { Result { try ImageExporter.export(image, to: url, as: type) } }.value
            if case .failure(let error) = result {
                NSAlert(error: error).runModal()
            }
        }
    }
}
