import AppKit
import SwiftUI

@main
struct RawImageApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // A single window: macOS already keeps the app to one instance and routes
        // files opened later to `application(_:open:)`.
        Window("RawImage", id: "main") {
            MainView()
                .environment(delegate.model)
        }
        .defaultSize(width: 1024, height: 768)
        .commands { AppCommands(model: delegate.model) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var keyMonitor: Any?

    override init() {
        super.init()
        // AppKit would otherwise treat a path argument as a document to open, and
        // skip creating the main window. We handle the argument ourselves below.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (`swift run`).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        #if DRYDOCK_UPDATES
        DrydockUpdater.checkAtLaunch()
        #endif

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleKey(event) ?? false }
            return handled ? nil : event
        }
        // Finder delivers its files before this point; `RawImage <path>` arrives as an argument.
        if model.files.folder == nil, let path = CommandLine.arguments.dropFirst().first,
           FileManager.default.fileExists(atPath: path) {
            model.open(URL(filePath: path))
        }
        if model.files.folder == nil {
            model.showBrowse = true
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { model.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Unmodified keys can't be menu shortcuts without breaking text fields.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.sheetParent == nil, !(window is NSPanel),
              event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        else { return false }

        let isEditingText = window.firstResponder is NSText
        switch event.specialKey {
        case .leftArrow? where !isEditingText && !model.showBrowse:
            model.showAdjacentImage(-1)
        case .rightArrow? where !isEditingText && !model.showBrowse:
            model.showAdjacentImage(1)
        case .f11?:
            window.toggleFullScreen(nil)
        default:
            guard event.keyCode == 53, model.showBrowse else { return false } // Escape
            model.showBrowse = false
        }
        return true
    }
}

struct AppCommands: Commands {
    @Bindable var model: AppModel

    var body: some Commands {
        #if DRYDOCK_UPDATES
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { DrydockUpdater.checkNow() }
        }
        #endif
        CommandGroup(replacing: .newItem) {
            Button("Browse…") { model.browseCurrentFolder() }
                .keyboardShortcut("o")
            Button("Show in Finder") { model.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.currentURL == nil)
            Button("Export…") { model.export() }
                .keyboardShortcut("e")
                .disabled(model.image == nil)
        }
        CommandGroup(before: .toolbar) {
            Toggle("File Browser", isOn: $model.showFileBrowser)
                .keyboardShortcut("b")
            Toggle("Info Panel", isOn: $model.showInfoPanel)
                .keyboardShortcut("i")
            Divider()
            Picker("Quality", selection: $model.filterMode) {
                ForEach(FilterMode.allCases) { Text($0.title).tag($0) }
            }
            Divider()
            Toggle("Fit to Window", isOn: $model.viewport.fitToWindow)
                .keyboardShortcut("0")
            ForEach([1, 2, 4], id: \.self) { level in
                Button("Zoom \(level)x") { model.viewport.setZoom(CGFloat(level)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(level)")))
            }
            Divider()
            Button("Previous Image") { model.showAdjacentImage(-1) }
                .keyboardShortcut("[")
            Button("Next Image") { model.showAdjacentImage(1) }
                .keyboardShortcut("]")
            Divider()
        }
    }
}
