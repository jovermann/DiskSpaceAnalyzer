import CoreGraphics
import Foundation

struct TreemapTile: Identifiable {
    var id: UUID { item.id }
    let item: DiskItem
    let rect: CGRect
    let depth: Int
}

struct TreemapLayout {
    let displayMode: TreemapDisplayMode

    init(displayMode: TreemapDisplayMode) {
        self.displayMode = displayMode
    }

    func tiles(for root: DiskItem, in bounds: CGRect) -> [TreemapTile] {
        guard root.size > 0, bounds.width > 1, bounds.height > 1 else { return [] }

        switch displayMode {
        case .files:
            let files = flattenedFiles(in: root)
            return squarifiedLayout(items: files, in: bounds, depth: 0).map {
                TreemapTile(item: $0.item, rect: $0.rect, depth: 0)
            }
        case .directoriesAndFiles:
            return layoutAllItems(item: root, in: bounds, depth: 0)
        case .directories:
            return layoutDirectories(item: root, in: bounds, depth: 0)
        }
    }

    private func layoutAllItems(item: DiskItem, in rect: CGRect, depth: Int) -> [TreemapTile] {
        var result = [TreemapTile(item: item, rect: rect, depth: depth)]
        guard item.isDirectory, !item.children.isEmpty, rect.width > 18, rect.height > 18 else {
            return result
        }

        let contentRect = rect.insetBy(dx: 3, dy: 3).insetBy(dx: 0, dy: depth == 0 ? 0 : 16)
        guard contentRect.width > 8, contentRect.height > 8 else {
            return result
        }

        for childLayout in squarifiedLayout(items: item.children, in: contentRect, depth: depth + 1) {
            result.append(contentsOf: layoutAllItems(item: childLayout.item, in: childLayout.rect, depth: depth + 1))
        }

        return result
    }

    private func layoutDirectories(item: DiskItem, in rect: CGRect, depth: Int) -> [TreemapTile] {
        guard item.isDirectory else { return [] }

        var result = [TreemapTile(item: item, rect: rect, depth: depth)]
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

    private func flattenedFiles(in item: DiskItem) -> [DiskItem] {
        if !item.isDirectory {
            return [item]
        }
        return item.children.flatMap(flattenedFiles(in:)).sorted {
            if $0.size == $1.size {
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            return $0.size > $1.size
        }
    }

    private func squarifiedLayout(items: [DiskItem], in rect: CGRect, depth: Int) -> [(item: DiskItem, rect: CGRect)] {
        let visibleItems = items.filter { $0.size > 0 }
        let total = visibleItems.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0, rect.width > 0, rect.height > 0 else { return [] }

        let scale = rect.width * rect.height / CGFloat(total)
        let entries = visibleItems.map { WeightedItem(item: $0, area: max(CGFloat($0.size) * scale, .leastNonzeroMagnitude)) }
        var remainingRect = rect
        var row: [WeightedItem] = []
        var rowMetrics = RowMetrics()
        var output: [(item: DiskItem, rect: CGRect)] = []
        var index = 0

        while index < entries.count {
            let entry = entries[index]
            let side = min(remainingRect.width, remainingRect.height)
            let candidateMetrics = rowMetrics.adding(entry)
            if row.isEmpty || candidateMetrics.worstAspectRatio(side: side) <= rowMetrics.worstAspectRatio(side: side) {
                row.append(entry)
                rowMetrics = candidateMetrics
                index += 1
            } else {
                output.append(contentsOf: layout(row: row, area: rowMetrics.sum, in: &remainingRect))
                row.removeAll()
                rowMetrics = RowMetrics()
            }
        }

        if !row.isEmpty {
            output.append(contentsOf: layout(row: row, area: rowMetrics.sum, in: &remainingRect))
        }

        return output
    }

    private func layout(row: [WeightedItem], area: CGFloat, in rect: inout CGRect) -> [(item: DiskItem, rect: CGRect)] {
        guard area > 0, rect.width > 0, rect.height > 0 else { return [] }

        var output: [(item: DiskItem, rect: CGRect)] = []
        output.reserveCapacity(row.count)

        if rect.width >= rect.height {
            let columnWidth = min(area / rect.height, rect.width)
            var y = rect.minY

            for (index, entry) in row.enumerated() {
                let height = index == row.count - 1 ? rect.maxY - y : entry.area / max(columnWidth, 1)
                output.append((entry.item, CGRect(x: rect.minX, y: y, width: max(columnWidth, 0), height: max(height, 0))))
                y += height
            }

            rect = CGRect(x: rect.minX + columnWidth, y: rect.minY, width: max(rect.width - columnWidth, 0), height: rect.height)
        } else {
            let rowHeight = min(area / rect.width, rect.height)
            var x = rect.minX

            for (index, entry) in row.enumerated() {
                let width = index == row.count - 1 ? rect.maxX - x : entry.area / max(rowHeight, 1)
                output.append((entry.item, CGRect(x: x, y: rect.minY, width: max(width, 0), height: max(rowHeight, 0))))
                x += width
            }

            rect = CGRect(x: rect.minX, y: rect.minY + rowHeight, width: rect.width, height: max(rect.height - rowHeight, 0))
        }

        return output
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
        return max((sideSquared * maximum) / (sum * sum), (sum * sum) / (sideSquared * minimum))
    }
}
