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

struct TreemapLayoutResult {
    let tiles: [TreemapTile]
    let hitTree: TreemapHitTree?
}

indirect enum TreemapHitTree {
    case tile(TreemapTile)
    case split(rect: CGRect, first: TreemapHitTree?, second: TreemapHitTree?)

    func tile(at point: CGPoint) -> TreemapTile? {
        switch self {
        case .tile(let tile):
            return tile.rect.contains(point) ? tile : nil
        case .split(let rect, let first, let second):
            guard rect.contains(point) else { return nil }
            return first?.tile(at: point) ?? second?.tile(at: point)
        }
    }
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
        layout(for: root, in: bounds).tiles
    }

    func layout(for root: DiskItem, in bounds: CGRect) -> TreemapLayoutResult {
        guard root.size > 0, bounds.width > 1, bounds.height > 1 else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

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
    ) -> TreemapLayoutResult {
        guard rect.width > 0, rect.height > 0, rect.isFinite else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        if !item.isDirectory {
            guard isRenderableFileRect(rect) else {
                return TreemapLayoutResult(tiles: [], hitTree: nil)
            }
            let tile = TreemapTile(
                item: item,
                rect: rect,
                depth: depth,
                colorURL: ancestors.last?.item.url ?? item.url.deletingLastPathComponent(),
                ancestors: ancestors
            )
            return TreemapLayoutResult(tiles: [tile], hitTree: .tile(tile))
        }

        guard !item.children.isEmpty, isRenderableRect(rect) else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        let directoryFrame = DirectoryFrame(item: item, rect: rect, depth: depth)
        let childAncestors = ancestors + [directoryFrame]

        return layoutFileChildren(
            binaryLayoutTree(items: item.children, in: rect),
            depth: depth,
            ancestors: childAncestors
        )
    }

    private func layoutFileChildren(
        _ tree: BinaryLayoutTree?,
        depth: Int,
        ancestors: [DirectoryFrame]
    ) -> TreemapLayoutResult {
        guard let tree else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        switch tree {
        case .leaf(let child, let rect):
            return layoutFiles(
                item: child,
                in: rect,
                depth: depth + 1,
                ancestors: ancestors
            )
        case .split(let rect, let first, let second):
            let firstResult = layoutFileChildren(first, depth: depth, ancestors: ancestors)
            let secondResult = layoutFileChildren(second, depth: depth, ancestors: ancestors)
            return combine(firstResult, secondResult, rect: rect)
        }
    }

    private func layoutDirectories(item: DiskItem, in rect: CGRect, depth: Int) -> TreemapLayoutResult {
        guard item.isDirectory else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        let directoryChildren = item.children.filter { $0.isDirectory && $0.size > 0 }
        guard !directoryChildren.isEmpty else {
            guard isRenderableRect(rect) else {
                return TreemapLayoutResult(tiles: [], hitTree: nil)
            }
            let tile = TreemapTile(item: item, rect: rect, depth: depth, colorURL: item.url, ancestors: [])
            return TreemapLayoutResult(tiles: [tile], hitTree: .tile(tile))
        }

        guard isRenderableRect(rect) else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        return layoutDirectoryChildren(binaryLayoutTree(items: directoryChildren, in: rect), depth: depth)
    }

    private func layoutDirectoryChildren(_ tree: BinaryLayoutTree?, depth: Int) -> TreemapLayoutResult {
        guard let tree else {
            return TreemapLayoutResult(tiles: [], hitTree: nil)
        }

        switch tree {
        case .leaf(let child, let rect):
            return layoutDirectories(item: child, in: rect, depth: depth + 1)
        case .split(let rect, let first, let second):
            let firstResult = layoutDirectoryChildren(first, depth: depth)
            let secondResult = layoutDirectoryChildren(second, depth: depth)
            return combine(firstResult, secondResult, rect: rect)
        }
    }

    private func combine(
        _ first: TreemapLayoutResult,
        _ second: TreemapLayoutResult,
        rect: CGRect
    ) -> TreemapLayoutResult {
        let tiles = first.tiles + second.tiles
        let hitTree: TreemapHitTree?

        if first.hitTree == nil, second.hitTree == nil {
            hitTree = nil
        } else {
            hitTree = .split(rect: rect, first: first.hitTree, second: second.hitTree)
        }

        return TreemapLayoutResult(tiles: tiles, hitTree: hitTree)
    }

    private func binaryLayoutTree(items: [DiskItem], in rect: CGRect) -> BinaryLayoutTree? {
        let visibleItems = items.filter { $0.size > 0 }
        guard !visibleItems.isEmpty, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else {
            return nil
        }

        if visibleItems.count == 1 {
            return .leaf(item: visibleItems[0], rect: rect)
        }

        let sortedItems = visibleItems.sorted {
            if $0.size == $1.size {
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            return $0.size > $1.size
        }

        return binaryLayoutTree(sortedItems: sortedItems, in: rect)
    }

    private func binaryLayoutTree(sortedItems: [DiskItem], in rect: CGRect) -> BinaryLayoutTree? {
        guard !sortedItems.isEmpty, rect.isFinite, rect.width >= minimumLayoutSide, rect.height >= minimumLayoutSide else {
            return nil
        }

        if sortedItems.count == 1 {
            return .leaf(item: sortedItems[0], rect: rect)
        }

        let total = sortedItems.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0 else { return nil }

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

        return .split(
            rect: rect,
            first: binaryLayoutTree(sortedItems: firstItems, in: firstRect),
            second: binaryLayoutTree(sortedItems: secondItems, in: secondRect)
        )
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

private indirect enum BinaryLayoutTree {
    case leaf(item: DiskItem, rect: CGRect)
    case split(rect: CGRect, first: BinaryLayoutTree?, second: BinaryLayoutTree?)
}

private extension CGRect {
    var isFinite: Bool {
        origin.x.isFinite && origin.y.isFinite && size.width.isFinite && size.height.isFinite
    }
}
