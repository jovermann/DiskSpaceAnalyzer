import AppKit
import Foundation

@MainActor
final class DiskAnalyzerModel: ObservableObject {
    @Published var selectedDirectory: URL?
    @Published var rootItem: DiskItem?
    @Published var progress = ScanProgress()
    @Published var isScanning = false
    @Published var status = "Choose a directory to scan."
    @Published var selectedInfoItem: DiskItem?
    @Published var errorMessage: String?
    @Published var selectedPalette: ColorPalette = .balanced
    @Published var displayMode: TreemapDisplayMode = .files
    @Published var minimumTilePixels = 2
    @Published var hoveredItem: DiskItem?
    @Published private(set) var recentDirectories: [URL] = []

    private var scanTask: Task<Void, Never>?
    private var didRunStartupScan = false
    private let recentDirectoriesKey = "recentDirectories"

    init() {
        recentDirectories = UserDefaults.standard.stringArray(forKey: recentDirectoriesKey)?
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) } ?? []
    }

    func presentDirectoryPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Scan"

        if panel.runModal() == .OK, let url = panel.url {
            startScan(url)
        }
    }

    func startScan(_ url: URL) {
        scanTask?.cancel()
        selectedDirectory = url
        rootItem = nil
        hoveredItem = nil
        progress = ScanProgress(scannedItems: 0, totalItems: 0, currentPath: url.path)
        isScanning = true
        errorMessage = nil
        status = "Preparing scan for \(url.path)"

        scanTask = Task {
            do {
                let scanner = DiskScanner()
                let item = try await scanner.scan(url: url) { [weak self] progress in
                    await MainActor.run {
                        self?.progress = progress
                        self?.status = "Scanning \(progress.currentPath)"
                    }
                }

                guard !Task.isCancelled else { return }
                rootItem = item
                isScanning = false
                rememberRecentDirectory(url)
                status = "Scanned \(item.fileCount) files in \(item.directoryCount) directories, \(item.size.formattedByteCount)."
            } catch is CancellationError {
                isScanning = false
                status = "Scan cancelled."
            } catch {
                isScanning = false
                errorMessage = error.localizedDescription
                status = "Scan failed."
            }
        }
    }

    func startStartupScanIfNeeded(_ url: URL?) {
        guard !didRunStartupScan, let url else { return }
        didRunStartupScan = true
        startScan(url)
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        status = "Scan cancelled."
    }

    func rescan() {
        guard let selectedDirectory else { return }
        startScan(selectedDirectory)
    }

    func showInfo(for item: DiskItem) {
        selectedInfoItem = item
    }

    func setHoveredItem(_ item: DiskItem?) {
        hoveredItem = item
    }

    func moveToTrash(_ url: URL) {
        do {
            var resultingURL: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
            status = "Moved \(url.lastPathComponent) to Trash."
            rescan()
        } catch {
            errorMessage = error.localizedDescription
            status = "Could not move \(url.lastPathComponent) to Trash."
        }
    }

    private func rememberRecentDirectory(_ url: URL) {
        let standardizedURL = url.standardizedFileURL
        var updated = recentDirectories.filter { $0.standardizedFileURL.path != standardizedURL.path }
        updated.insert(standardizedURL, at: 0)
        recentDirectories = Array(updated.prefix(5))
        UserDefaults.standard.set(recentDirectories.map(\.path), forKey: recentDirectoriesKey)
    }
}
