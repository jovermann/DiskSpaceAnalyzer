import AppKit
import SwiftUI

@main
struct DiskSpaceAnalyzerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = DiskAnalyzerModel()
    private let options: CommandLineOptions

    init() {
        let parsedOptions = CommandLineOptions.parse()
        if let debugDirectory = parsedOptions.debugAspectRatioDirectory {
            CommandLineTool.runDebugAspectRatioAndExit(directory: debugDirectory)
        }
        options = parsedOptions
    }

    var body: some Scene {
        WindowGroup("DiskSpaceAnalyzer") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 620)
                .navigationTitle(windowTitle)
                .onAppear {
                    model.startStartupScanIfNeeded(options.startupDirectory)
                    if let openedDirectory = appDelegate.consumePendingDirectory() {
                        model.startScan(openedDirectory)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .diskSpaceAnalyzerDidOpenDirectory)) { _ in
                    if let openedDirectory = appDelegate.consumePendingDirectory() {
                        model.startScan(openedDirectory)
                    }
                }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan Directory...") {
                    model.presentDirectoryPicker()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }
        }
    }

    private var windowTitle: String {
        guard let selectedDirectory = model.selectedDirectory else {
            return "DiskSpaceAnalyzer"
        }

        let name = selectedDirectory.lastPathComponent.isEmpty ? selectedDirectory.path : selectedDirectory.lastPathComponent
        return "\(name) - DiskSpaceAnalyzer"
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var pendingDirectory: URL?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        if let directory = filenames.map({ URL(fileURLWithPath: $0) }).first(where: isDirectory(_:)) {
            pendingDirectory = directory
            NotificationCenter.default.post(name: .diskSpaceAnalyzerDidOpenDirectory, object: nil)
            sender.reply(toOpenOrPrint: .success)
        } else {
            sender.reply(toOpenOrPrint: .failure)
        }
    }

    func consumePendingDirectory() -> URL? {
        defer { pendingDirectory = nil }
        return pendingDirectory
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

extension Notification.Name {
    static let diskSpaceAnalyzerDidOpenDirectory = Notification.Name("diskSpaceAnalyzerDidOpenDirectory")
}
