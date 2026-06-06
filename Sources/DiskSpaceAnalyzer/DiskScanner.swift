import Foundation

enum DiskScanError: LocalizedError {
    case inaccessible(URL)

    var errorDescription: String? {
        switch self {
        case .inaccessible(let url):
            return "Could not read \(url.path)."
        }
    }
}

struct DiskScanner {
    typealias ProgressHandler = @Sendable (ScanProgress) async -> Void
    private let progressInterval: TimeInterval = 0.2

    func scan(url rootURL: URL, progress: @escaping ProgressHandler) async throws -> DiskItem {
        let reachable = try rootURL.checkResourceIsReachable()
        guard reachable else {
            throw DiskScanError.inaccessible(rootURL)
        }

        let total = try countItems(under: rootURL)
        var state = ScanProgress(scannedItems: 0, totalItems: max(total, 1), currentPath: rootURL.path)
        var lastProgressDate = Date.distantPast
        await progress(state)

        let item = try await scanItem(
            rootURL,
            progressState: &state,
            lastProgressDate: &lastProgressDate,
            progress: progress
        )
        await progress(ScanProgress(scannedItems: state.totalItems, totalItems: state.totalItems, currentPath: rootURL.path))
        return item
    }

    private func countItems(under rootURL: URL) throws -> Int {
        var count = 1
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return count
        }

        for case _ as URL in enumerator {
            count += 1
            if count % 512 == 0 {
                try Task.checkCancellation()
            }
        }
        try Task.checkCancellation()
        return count
    }

    private func scanItem(
        _ url: URL,
        progressState: inout ScanProgress,
        lastProgressDate: inout Date,
        progress: @escaping ProgressHandler
    ) async throws -> DiskItem {
        try Task.checkCancellation()

        let values = try url.resourceValues(forKeys: [
            .isDirectoryKey,
            .isRegularFileKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey,
            .isSymbolicLinkKey
        ])

        let isDirectory = values.isDirectory == true && values.isSymbolicLink != true
        progressState.scannedItems += 1
        progressState.currentPath = url.path

        let now = Date()
        if now.timeIntervalSince(lastProgressDate) >= progressInterval || progressState.scannedItems == progressState.totalItems {
            lastProgressDate = now
            await progress(progressState)
        }

        if isDirectory {
            let childrenURLs = childURLs(for: url)
            var children: [DiskItem] = []
            children.reserveCapacity(childrenURLs.count)

            for childURL in childrenURLs {
                do {
                    try Task.checkCancellation()
                    let child = try await scanItem(
                        childURL,
                        progressState: &progressState,
                        lastProgressDate: &lastProgressDate,
                        progress: progress
                    )
                    children.append(child)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    continue
                }
            }

            let sortedChildren = children.sorted {
                if $0.size == $1.size {
                    return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                }
                return $0.size > $1.size
            }

            return DiskItem(
                url: url,
                name: url.lastPathComponent,
                size: sortedChildren.reduce(0) { $0 + $1.size },
                isDirectory: true,
                children: sortedChildren,
                fileCount: sortedChildren.reduce(0) { $0 + $1.fileCount },
                directoryCount: sortedChildren.reduce(1) { $0 + $1.directoryCount }
            )
        }

        let allocatedSize = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0
        return DiskItem(
            url: url,
            name: url.lastPathComponent,
            size: Int64(allocatedSize),
            isDirectory: false,
            children: [],
            fileCount: 1,
            directoryCount: 0
        )
    }

    private func childURLs(for url: URL) -> [URL] {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isRegularFileKey,
            .fileSizeKey,
            .fileAllocatedSizeKey,
            .totalFileAllocatedSizeKey,
            .isSymbolicLinkKey
        ]

        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        return urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}
