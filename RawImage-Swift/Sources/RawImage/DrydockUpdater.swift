#if DRYDOCK_UPDATES
import AppKit
import CryptoKit

/// Updates from Drydock (registry.dodd.rocks). Only builds published to Drydock have it: they are built
/// with `-Xswiftc -DDRYDOCK_UPDATES`; local and other builds leave this file out entirely.
///
/// Asks Drydock whether there is a newer release, and if the user agrees downloads its zip, checks the
/// sha256, unpacks it, and has a small shell script swap the bundle and relaunch once this app has quit.
@MainActor
enum DrydockUpdater {
    private static let project = "rawimage"
    private static let server = "https://registry.dodd.rocks"
    private static var busy = false

    private struct Check: Decodable {
        struct Release: Decodable { let notes: String? }
        struct Asset: Decodable { let name: String; let sha256: String; let url: URL }
        let updateAvailable: Bool
        let latestVersion: String?
        let release: Release?
        let asset: Asset?
    }

    private struct UpdateError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// A quiet check shortly after launch: says nothing unless there is an update.
    static func checkAtLaunch() {
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            await check(userInitiated: false)
        }
    }

    /// The "Check for Updates…" menu item: also says when there is nothing new or the check failed.
    static func checkNow() {
        Task { await check(userInitiated: true) }
    }

    private static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private static func check(userInitiated: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            var url = URLComponents(string: "\(server)/api/v1/projects/\(project)/update")!
            #if arch(arm64)
            let arch = "arm64"
            #else
            let arch = "x64"
            #endif
            url.queryItems = [
                .init(name: "version", value: currentVersion),
                .init(name: "platform", value: "macos"),
                .init(name: "arch", value: arch),
                .init(name: "ext", value: "zip"),
            ]
            let (data, response) = try await URLSession.shared.data(from: url.url!)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("Drydock answered \((response as? HTTPURLResponse)?.statusCode ?? 0).")
            }
            let result = try JSONDecoder().decode(Check.self, from: data)
            guard result.updateAvailable, let asset = result.asset else {
                if userInitiated { inform("You're up to date.", "\(appName) \(currentVersion) is the latest version.") }
                return
            }
            let version = result.latestVersion ?? "?"
            guard ask(version: version, notes: result.release?.notes) else { return }
            try await install(asset)
        } catch {
            if userInitiated { inform("Couldn't update \(appName).", error.localizedDescription) }
            else { NSLog("\(appName): update check failed: \(error)") }
        }
    }

    private static var appName: String {
        Bundle.main.infoDictionary?["CFBundleName"] as? String ?? ProcessInfo.processInfo.processName
    }

    private static func ask(version: String, notes: String?) -> Bool {
        let alert = NSAlert()
        alert.messageText = "\(appName) \(version) is available"
        var text = "You have \(currentVersion). Install the update and relaunch?"
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            text += "\n\n" + (notes.count > 1200 ? String(notes.prefix(1200)) + "…" : notes)
        }
        alert.informativeText = text
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func inform(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private static func install(_ asset: Check.Asset) async throws {
        let target = URL(fileURLWithPath: Bundle.main.bundlePath)
        guard FileManager.default.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            throw UpdateError("\(target.deletingLastPathComponent().path) isn't writable, so the app can't be replaced.")
        }

        let (download, response) = try await URLSession.shared.download(from: asset.url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError("The download failed.") }
        let digest = SHA256.hash(data: try Data(contentsOf: download)).map { String(format: "%02x", $0) }.joined()
        guard digest == asset.sha256.lowercased() else { throw UpdateError("The download's checksum doesn't match.") }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("drydock-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", download.path, work.path])
        guard let app = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" })
        else { throw UpdateError("The download has no app in it.") }

        // Runs on after this app quits: wait for it to exit, swap the bundle (putting the old one back
        // if the copy fails), relaunch.
        let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            old="$3.old-$$"
            mv "$3" "$old" || exit 1
            if ditto "$2" "$3"; then rm -rf "$old"; else rm -rf "$3"; mv "$old" "$3"; fi
            xattr -dr com.apple.quarantine "$3" 2>/dev/null
            rm -rf "$4"
            open "$3"
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "drydock-update",
                             String(ProcessInfo.processInfo.processIdentifier), app.path, target.path, work.path]
        try process.run()
        NSApp.terminate(nil)
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError("\(tool) failed (\(process.terminationStatus)).") }
    }
}
#endif
