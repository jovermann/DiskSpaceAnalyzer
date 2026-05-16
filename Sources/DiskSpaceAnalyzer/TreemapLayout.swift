import CoreGraphics
import Foundation

struct TreemapTile: Identifiable {
    var id: UUID { item.id }
    let item: DiskItem
    let rect: CGRect
    let depth: Int
    let colorURL: URL
    let ancestors: [DirectoryFrame]
}

struct DirectoryFrame: Hashable {
    let item: DiskItem
    let rect: CGRect
    let depth: Int
}

struct TreemapLayout {
    let displayMode: TreemapDisplayMode
    let minimumTilePixels: Int
    private let minimumLayoutSide: CGFloat = 0.5

    init(displayMode: TreemapDisplayMode, minimumTilePixels: Int = 2) {
        self.displayMode = displayMode
        self.minimumTilePixels = minimumTilePixels
    }

    func tiles(for root: DiskItem, in bounds: CGRect) -> [TreemapTile] {
        guard root.size > 0, bounds.width > 1, bounds.height > 1 else { return [] }

        switch displayMode {
        case .files:
            return layoutFiles(item: root, in: bounds, depth: 0, ancestors: [])
        case .directories:
            return layoutDirectories(item: root, in: bounds, depth: 0)
        }
    }

    private func layoutFiles(
        item: DiskItem,
        in rect: CGRect,
        depth: Int,
        ancestors: [DirectoryFrame]
    ) -> [TreemapTile] {
        guard rect.width > 0, rect.height > 0, rect.isFinite else { return [] }

        if !item.isDirectory {
            guard isRenderableFileRect(rect) else { return [] }
            return [TreemapTile(
                item: item,
                rect: rect,
                depth: depth,
                colorURL: ancestors.last?.item.url ?? item.url.deletingLastPathComponent(),
                ancestors: ancestors
            )]
        }

        guard !item.children.isEmpty, isRenderableRect(rect) else {
            return []
        }

        let directoryFrame = DirectoryFrame(item: item, rect: rect, depth: depth)
        let childAncestors = ancestors + [directoryFrame]

        var result: [TreemapTile] = []
        for childLayout in binaryLayout(items: item.children, in: rect) {
            result.append(contentsOf: layoutFiles(
                item: childLayout.item,
                in: childLayout.rect,
                depth: depth + 1,
                ancestors: childAncestors
            ))
        }

        return result
    }

    private func layoutDirectories(item: DiskItem, in rect: CGRect, depth: Int) -> [TreemapTile] {
        guard item.isDirectory else { return [] }

        var result = [TreemapTile(item: item, rect: rect, depth: depth, colorURL: item.url, ancestors: [])]
        let directoryChildren = item.children.filter { $0.isDirectory && $0.size > 0 }
        guard !directoryChildren.isEmpty, rect.width > 18, rect.height > 18, isRenderableRect(rect) else {
            return result
        }

        let contentRect = rect.insetBy(dx: 3, dy: 3).insetBy(dx: 0, dy: depth == 0 ? 0 : 16)
        guard contentRect.width > 8, contentRect.height > 8 else {
            return result
        }

        for childLayout in binaryLayout(items: directoryChildren, in: contentRect) {
            result.append(contentsOf: layoutDirectories(item: childLayout.item, in: childLayout.rect, depth: depth + 1))
        }

        return result
    }

    private func binaryLayout(items: [DiskItem], in rect: CGRect) -> [(item: DiskItem, rect: CGRect)] {
        let visibleItems = items.filter { $0.size > 0 }
        guard !visibleItems.isEmpty, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else {
            return []
        }

        if visibleItems.count == 1 {
            return [(visibleItems[0], rect)]
        }

        let sortedItems = visibleItems.sorted {
            if $0.size == $1.size {
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            return $0.size > $1.size
        }

        return binaryLayout(sortedItems: sortedItems, in: rect)
    }

    private func binaryLayout(sortedItems: [DiskItem], in rect: CGRect) -> [(item: DiskItem, rect: CGRect)] {
        guard !sortedItems.isEmpty, rect.isFinite, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else {
            return []
        }

        if sortedItems.count == 1 {
            return [(sortedItems[0], rect)]
        }

        let total = sortedItems.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0 else { return [] }

        let splitIndex = balancedSplitIndex(for: sortedItems, total: total)
        let firstItems = Array(sortedItems[..<splitIndex])
        let secondItems = Array(sortedItems[splitIndex...])
        let firstSize = firstItems.reduce(Int64(0)) { $0 + $1.size }
        let fraction = CGFloat(Double(firstSize) / Double(total))

        let firstRect: CGRect
        let secondRect: CGRect

        if rect.width >= rect.height {
            let firstWidth = min(max(rect.width * fraction, 0), rect.width)
            firstRect = CGRect(x: rect.minX, y: rect.minY, width: firstWidth, height: rect.height)
            secondRect = CGRect(x: rect.minX + firstWidth, y: rect.minY, width: max(rect.width - firstWidth, 0), height: rect.height)
        } else {
            let firstHeight = min(max(rect.height * fraction, 0), rect.height)
            firstRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: firstHeight)
            secondRect = CGRect(x: rect.minX, y: rect.minY + firstHeight, width: rect.width, height: max(rect.height - firstHeight, 0))
        }

        return binaryLayout(sortedItems: firstItems, in: firstRect) +
            binaryLayout(sortedItems: secondItems, in: secondRect)
    }

    private func balancedSplitIndex(for items: [DiskItem], total: Int64) -> Int {
        guard items.count > 1 else { return 1 }

        let half = Double(total) / 2
        var sum: Int64 = 0
        var bestIndex = 1
        var bestDelta = Double.greatestFiniteMagnitude

        for index in 0..<(items.count - 1) {
            sum += items[index].size
            let delta = abs(Double(sum) - half)
            if delta < bestDelta {
                bestDelta = delta
                bestIndex = index + 1
            }
        }

        return min(max(bestIndex, 1), items.count - 1)
    }

    private func isRenderableFileRect(_ rect: CGRect) -> Bool {
        isRenderableRect(rect)
    }

    private func isRenderableRect(_ rect: CGRect) -> Bool {
        let minimum = CGFloat(minimumTilePixels)
        guard minimum > 0 else {
            return rect.width > 0 && rect.height > 0
        }
        return rect.width >= minimum && rect.height >= minimum
    }
}

private extension CGRect {
    var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
    }
}
