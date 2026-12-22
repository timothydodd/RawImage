import Foundation
import Observation
import RawImageCore

/// The images in the current folder, narrowed by the search text.
@MainActor @Observable
final class FileList {
    private(set) var folder: URL?
    private(set) var error: String?
    private var all: [URL] = []
    var searchText = ""

    /// Files whose name contains every search word.
    var visible: [URL] {
        let words = searchText.split(separator: " ")
        guard !words.isEmpty else { return all }
        return all.filter { url in
            words.allSatisfy { url.lastPathComponent.localizedCaseInsensitiveContains($0) }
        }
    }

    func load(folder: URL) {
        if folder != self.folder {
            all = []
            searchText = ""
        }
        self.folder = folder
        error = nil
        Task {
            let result = await Task.detached { Result { try ImageLoader.images(in: folder) } }.value
            guard folder == self.folder else { return }
            switch result {
            case .success(let urls): all = urls
            case .failure(let failure): error = failure.localizedDescription
            }
        }
    }

    /// The next or previous visible file, wrapping around.
    func neighbor(of url: URL?, step: Int) -> URL? {
        let files = visible
        guard !files.isEmpty else { return nil }
        // Compare paths: the same file can arrive as differently built URLs.
        guard let index = files.firstIndex(where: { $0.path == url?.path }) else {
            return step > 0 ? files.first : files.last
        }
        return files[(index + step + files.count) % files.count]
    }
}
