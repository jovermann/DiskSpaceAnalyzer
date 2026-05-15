import CoreGraphics
import Foundation

struct TreemapTile: Identifiable {
    var id: UUID { item.id }
    let item: DiskItem
    let rect: CGRect
    let depth: Int
    let colorURL: URL
}

struct TreemapLayout {
    let displayMode: TreemapDisplayMode
    private let minimumLayoutSide: CGFloat = 0.5
    private let minimumFileTileSide: CGFloat = 2
    private let minimumFileTileArea: CGFloat = 12
    private let maximumFileTiles = 2_000

    init(displayMode: TreemapDisplayMode) {
        self.displayMode = displayMode
    }

    func tiles(for root: DiskItem, in bounds: CGRect) -> [TreemapTile] {
        guard root.size > 0, bounds.width > 1, bounds.height > 1 else { return [] }

        switch displayMode {
        case .files:
            var remainingTiles = maximumFileTiles
            return layoutFiles(item: root, in: bounds, depth: 0, remainingTiles: &remainingTiles)
        case .directories:
            return layoutDirectories(item: root, in: bounds, depth: 0)
        }
    }

    private func layoutFiles(
        item: DiskItem,
        in rect: CGRect,
        depth: Int,
        parentDirectoryURL: URL? = nil,
        remainingTiles: inout Int
    ) -> [TreemapTile] {
        guard rect.width > 0, rect.height > 0, rect.isFinite else { return [] }

        if !item.isDirectory {
            guard remainingTiles > 0, isRenderableFileRect(rect) else { return [] }
            remainingTiles -= 1
            return [TreemapTile(item: item, rect: rect, depth: depth, colorURL: parentDirectoryURL ?? item.url.deletingLastPathComponent())]
        }

        guard !item.children.isEmpty else {
            return []
        }

        if shouldAggregateDirectory(item, in: rect, depth: depth, remainingTiles: remainingTiles) {
            guard remainingTiles > 0 else { return [] }
            remainingTiles -= 1
            return [TreemapTile(item: item, rect: rect, depth: depth, colorURL: item.url)]
        }

        var result: [TreemapTile] = []
        for childLayout in squarifiedLayout(items: item.children, in: rect, depth: depth + 1) {
            result.append(contentsOf: layoutFiles(
                item: childLayout.item,
                in: childLayout.rect,
                depth: depth + 1,
                parentDirectoryURL: item.url,
                remainingTiles: &remainingTiles
            ))

            if remainingTiles <= 0 {
                break
            }
        }

        return result
    }

    private func shouldAggregateDirectory(_ item: DiskItem, in rect: CGRect, depth: Int, remainingTiles: Int) -> Bool {
        remainingTiles <= 1 ||
            rect.width < 8 ||
            rect.height < 8 ||
            rect.width * rect.height < 96 ||
            (depth > 0 && item.fileCount > remainingTiles)
    }

    private func isRenderableFileRect(_ rect: CGRect) -> Bool {
        rect.width >= minimumFileTileSide &&
            rect.height >= minimumFileTileSide &&
            rect.width * rect.height >= minimumFileTileArea
    }

    private func layoutDirectories(item: DiskItem, in rect: CGRect, depth: Int) -> [TreemapTile] {
        guard item.isDirectory else { return [] }

        var result = [TreemapTile(item: item, rect: rect, depth: depth, colorURL: item.url)]
        let directoryChildren = item.children.filter { $0.isDirectory && $0.size > 0 }
        guard !directoryChildren.isEmpty, rect.width > 18, rect.height > 18 else {
            return result
        }

        let contentRect = rect.insetBy(dx: 3, dy: 3).insetBy(dx: 0, dy: depth == 0 ? 0 : 16)
        guard contentRect.width > 8, contentRect.height > 8 else {
            return result
        }

        for childLayout in squarifiedLayout(items: directoryChildren, in: contentRect, depth: depth + 1) {
            result.append(contentsOf: layoutDirectories(item: childLayout.item, in: childLayout.rect, depth: depth + 1))
        }

        return result
    }

    private func squarifiedLayout(items: [DiskItem], in rect: CGRect, depth: Int) -> [(item: DiskItem, rect: CGRect)] {
        let visibleItems = items.filter { $0.size > 0 }
        let total = visibleItems.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else { return [] }

        let scale = rect.width * rect.height / CGFloat(total)
        let entries = visibleItems.map { WeightedItem(item: $0, area: max(CGFloat($0.size) * scale, .leastNonzeroMagnitude)) }
        var remainingRect = rect
        var output: [(item: DiskItem, rect: CGRect)] = []
        var index = 0

        while index < entries.count && remainingRect.width >= minimumLayoutSide && remainingRect.height >= minimumLayoutSide {
            let side = min(remainingRect.width, remainingRect.height)
            var row: [WeightedItem] = []
            var rowMetrics = RowMetrics()

            while index < entries.count {
                let entry = entries[index]
                let candidateMetrics = rowMetrics.adding(entry)

                guard !row.isEmpty else {
                    row.append(entry)
                    rowMetrics = candidateMetrics
                    index += 1
                    continue
                }

                if candidateMetrics.worstAspectRatio(side: side) <= rowMetrics.worstAspectRatio(side: side) {
                    row.append(entry)
                    rowMetrics = candidateMetrics
                    index += 1
                } else {
                    break
                }
            }

            let previousRect = remainingRect
            let rowRects = layout(row: row, area: rowMetrics.sum, in: &remainingRect)
            output.append(contentsOf: rowRects)

            if rowRects.isEmpty || !remainingRect.isFinite || !remainingRect.isMeaningfullySmaller(than: previousRect) {
                index = appendRemaining(entries: entries, startingAt: index, in: remainingRect, to: &output)
                break
            }
        }

        if index < entries.count, remainingRect.width > 0, remainingRect.height > 0 {
            _ = appendRemaining(entries: entries, startingAt: index, in: remainingRect, to: &output)
        }

        return output
    }

    private func appendRemaining(
        entries: [WeightedItem],
        startingAt index: Int,
        in rect: CGRect,
        to output: inout [(item: DiskItem, rect: CGRect)]
    ) -> Int {
        guard index < entries.count, rect.width > 0, rect.height > 0 else { return entries.count }

        let remainingEntries = entries[index...]
        let totalArea = remainingEntries.reduce(CGFloat(0)) { $0 + $1.area }
        guard totalArea > 0 else { return entries.count }

        var cursor = rect.minY
        for entryIndex in index..<entries.count {
            let entry = entries[entryIndex]
            let isLast = entryIndex == entries.count - 1
            let height = isLast ? rect.maxY - cursor : rect.height * (entry.area / totalArea)
            let itemRect = CGRect(x: rect.minX, y: cursor, width: rect.width, height: max(height, 0))
            if itemRect.width > 0, itemRect.height > 0, itemRect.isFinite {
                output.append((entry.item, itemRect))
            }
            cursor += height
        }

        return entries.count
    }

    private func layout(row: [WeightedItem], area: CGFloat, in rect: inout CGRect) -> [(item: DiskItem, rect: CGRect)] {
        guard area > 0, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else { return [] }

        var output: [(item: DiskItem, rect: CGRect)] = []
        output.reserveCapacity(row.count)

        if rect.width >= rect.height {
            let columnWidth = min(max(area / rect.height, minimumLayoutSide), rect.width)
            var y = rect.minY

            for (index, entry) in row.enumerated() {
                let height = index == row.count - 1 ? rect.maxY - y : entry.area / columnWidth
                output.append((entry.item, CGRect(x: rect.minX, y: y, width: max(columnWidth, 0), height: max(height, 0))))
                y += height
            }

            rect = CGRect(x: rect.minX + columnWidth, y: rect.minY, width: max(rect.width - columnWidth, 0), height: rect.height)
        } else {
            let rowHeight = min(max(area / rect.width, minimumLayoutSide), rect.height)
            var x = rect.minX

            for (index, entry) in row.enumerated() {
                let width = index == row.count - 1 ? rect.maxX - x : entry.area / rowHeight
                output.append((entry.item, CGRect(x: x, y: rect.minY, width: max(width, 0), height: max(rowHeight, 0))))
                x += width
            }

            rect = CGRect(x: rect.minX, y: rect.minY + rowHeight, width: rect.width, height: max(rect.height - rowHeight, 0))
        }

        return output.filter { $0.rect.width > 0 && $0.rect.height > 0 && $0.rect.isFinite }
    }
}

private extension CGRect {
    var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
    }

    func isMeaningfullySmaller(than previous: CGRect) -> Bool {
        width < previous.width - 0.0001 || height < previous.height - 0.0001
    }
}

private struct WeightedItem {
    let item: DiskItem
    let area: CGFloat
}

private struct RowMetrics {
    var sum: CGFloat = 0
    var minimum: CGFloat = .greatestFiniteMagnitude
    var maximum: CGFloat = 0

    func adding(_ item: WeightedItem) -> RowMetrics {
        RowMetrics(
            sum: sum + item.area,
            minimum: min(minimum, item.area),
            maximum: max(maximum, item.area)
        )
    }

    func worstAspectRatio(side: CGFloat) -> CGFloat {
        guard sum > 0, side > 0, minimum > 0 else {
            return .greatestFiniteMagnitude
        }

        let sideSquared = side * side
        let wide = (sideSquared * maximum) / (sum * sum)
        let tall = (sum * sum) / (sideSquared * minimum)
        guard wide.isFinite, tall.isFinite else {
            return .greatestFiniteMagnitude
        }

        return max(wide, tall)
    }
}
