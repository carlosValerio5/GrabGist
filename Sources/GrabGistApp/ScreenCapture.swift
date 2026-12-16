import AppKit
import CoreGraphics
import GrabGistCore

/// Region capture through macOS's own `screencapture -i` selection UI.
enum ScreenCapture {
    static func hasPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Shows the system prompt the first time; returns false until the user allows it.
    static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    @MainActor
    static func explainPermission() {
        let alert = NSAlert()
        alert.messageText = "GrabGist needs Screen Recording permission"
        alert.informativeText = """
        macOS only lets GrabGist see what's on screen after you allow it. Turn on GrabGist in \
        System Settings → Privacy & Security → Screen & System Audio Recording, then quit and reopen GrabGist.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Lets the user drag a region. Returns PNG data, or nil if they pressed Escape.
    static func captureRegion() async throws -> Data? {
        let workspace = try TemporaryWorkspace(prefix: "GrabGist-capture")
        defer { workspace.remove() }
        let file = workspace.url.appending(path: "capture.png")
        _ = try await FoundationProcessRunner().run(
            URL(filePath: "/usr/sbin/screencapture"),
            arguments: ["-i", "-x", "-o", file.path(percentEncoded: false)],
            currentDirectory: nil,
            environment: nil,
            stdin: nil,
            timeout: .seconds(300)
        )
        return try? Data(contentsOf: file)
    }
}
