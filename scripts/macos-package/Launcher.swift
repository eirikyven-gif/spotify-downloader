import AppKit
import Darwin

final class Launcher: NSObject, NSApplicationDelegate {
    private let server = Process()
    private var address: URL?
    private var logURL: URL?
    private var ready = false
    private var quitting = false
    private var showingError = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        let openItem = appMenu.addItem(
            withTitle: "Åpne i nettleseren", action: #selector(openBrowser), keyEquivalent: "o"
        )
        openItem.target = self
        appMenu.addItem(withTitle: "Avslutt spotDL", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = mainMenu

        do {
            try startServer()
            waitForServer(until: .now() + .seconds(90))
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func startServer() throws {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let work = home.appendingPathComponent("Library/Application Support/spotDL", isDirectory: true)
        let log = home.appendingPathComponent("Library/Logs/spotDL.log")
        logURL = log
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        try files.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: log, options: .atomic)
        let output = try FileHandle(forWritingTo: log)

        let port = try localPort()
        let url = URL(string: "http://127.0.0.1:\(port)/")!
        address = url
        let bin = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = bin.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        // The launcher opens the browser after the HTTP server is ready.
        environment["BROWSER"] = "/usr/bin/true"
        server.environment = environment
        server.currentDirectoryURL = work
        server.standardOutput = output
        server.standardError = output
        server.executableURL = bin.appendingPathComponent("spotdl")
        server.arguments = [
            "web", "--host", "127.0.0.1", "--port", String(port), "--keep-alive",
            "--ffmpeg", bin.appendingPathComponent("ffmpeg").path,
            "--allowed-origins", "http://127.0.0.1:\(port)"
        ]
        server.terminationHandler = { [weak self] _ in
            try? output.close()
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.quitting {
                    NSApp.reply(toApplicationShouldTerminate: true)
                } else {
                    self.showError("spotDL-serveren stoppet.")
                }
            }
        }
        try server.run()
    }

    private func localPort() throws -> UInt16 {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw socketError() }
        defer { close(descriptor) }

        var name = sockaddr_in()
        name.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        name.sin_family = sa_family_t(AF_INET)
        name.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let portLength = length
        let result = withUnsafeMutablePointer(to: &name) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                guard Darwin.bind(descriptor, socketAddress, portLength) == 0 else { return Int32(-1) }
                return getsockname(descriptor, socketAddress, &length)
            }
        }
        guard result == 0 else { throw socketError() }
        return UInt16(bigEndian: name.sin_port)
    }

    private func socketError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }

    private func waitForServer(until deadline: DispatchTime) {
        guard !quitting, server.isRunning, let address = address else { return }
        guard DispatchTime.now() < deadline else {
            showError("spotDL-serveren svarte ikke innen 90 sekunder.")
            return
        }
        let request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let page = data.flatMap { String(data: $0, encoding: .utf8) }
            let available = (response as? HTTPURLResponse)?.statusCode == 200 && page?.contains("spotDL") == true
            DispatchQueue.main.async {
                guard let self = self, !self.quitting, self.server.isRunning else { return }
                if available {
                    self.ready = true
                    self.openBrowser()
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
                        self.waitForServer(until: deadline)
                    }
                }
            }
        }.resume()
    }

    @objc private func openBrowser() {
        if ready, let address = address {
            NSWorkspace.shared.open(address)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openBrowser()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitting = true
        guard server.isRunning else { return .terminateNow }
        server.terminate()
        return .terminateLater
    }

    private func showError(_ message: String) {
        guard !quitting, !showingError else { return }
        showingError = true
        ready = false
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "spotDL kunne ikke åpnes"
        alert.informativeText = message
        alert.addButton(withTitle: "Avslutt")
        let log = logURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        if log != nil {
            alert.addButton(withTitle: "Vis logg")
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn, let log = log {
            NSWorkspace.shared.activateFileViewerSelecting([log])
        }
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let launcher = Launcher()
app.setActivationPolicy(.regular)
app.delegate = launcher
app.run()
