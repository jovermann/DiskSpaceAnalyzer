import AppKit
import CryptoKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        VStack(spacing: 0) {
            mainContent
            Divider()
            StatusBar()
        }
        .toolbar {
            ToolbarItemGroup {
                Button {
                    model.presentDirectoryPicker()
                } label: {
                    Label("Choose Directory", systemImage: "folder")
                }

                Button {
                    model.rescan()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .disabled(model.selectedDirectory == nil || model.isScanning)

                Picker("Palette", selection: $model.selectedPalette) {
                    ForEach(ColorPalette.allCases) { palette in
                        Text(palette.name)
                            .tag(palette)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 150)
                .help("Color Palette")

                Picker("Items", selection: $model.displayMode) {
                    ForEach(TreemapDisplayMode.allCases) { mode in
                        Text(mode.name)
                            .tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 150)
                .help("Items to Display")

                Picker("Min px", selection: $model.minimumTilePixels) {
                    ForEach(0...5, id: \.self) { value in
                        Text("\(value) px")
                            .tag(value)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 90)
                .help("Minimum tile size in pixels")
            }
        }
        .sheet(item: $model.selectedInfoItem) { item in
            FileInfoView(item: item)
        }
        .alert("DiskSpaceAnalyzer", isPresented: errorBinding) {
            Button("OK", role: .cancel) {
                model.errorMessage = nil
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var mainContent: some View {
        ZStack {
            if let rootItem = model.rootItem {
                TreemapView(root: rootItem)
                    .padding(12)
            } else {
                EmptyStateView()
                    .padding(24)
            }

            if model.isScanning {
                ScanningOverlay()
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }
}

private struct EmptyStateView: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "internaldrive")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("No directory scanned")
                .font(.title2)
                .fontWeight(.semibold)

            Button {
                model.presentDirectoryPicker()
            } label: {
                Label("Choose Directory", systemImage: "folder")
            }
            .controlSize(.large)

            if !model.recentDirectories.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent Directories")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(model.recentDirectories, id: \.path) { url in
                        Button {
                            model.startScan(url)
                        } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath")
                                Text(url.path)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                            }
                        }
                        .buttonStyle(.link)
                    }
                }
                .frame(width: 420)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ScanningOverlay: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Scanning directory")
                .font(.headline)

            ProgressView(value: model.progress.fraction)
                .progressViewStyle(.linear)
                .frame(width: 440)

            HStack {
                Text("\(model.progress.scannedItems) of \(model.progress.totalItems) items")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    model.cancelScan()
                } label: {
                    Label("Cancel Scan", systemImage: "xmark.circle")
                }
            }

            Text(model.progress.currentPath)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 440)
        }
        .padding(22)
        .frame(width: 500)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(radius: 12)
    }
}

private struct StatusBar: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        HStack(spacing: 12) {
            HoverStatusText(baseText: model.status)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let root = model.rootItem {
                Text(root.size.formattedByteCount)
                Text("\(root.fileCount) files")
                Text("\(max(root.directoryCount - 1, 0)) folders")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct HoverStatusText: NSViewRepresentable {
    let baseText: String

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSTextField {
        let textField = NSTextField(labelWithString: baseText)
        textField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        textField.textColor = .secondaryLabelColor
        textField.lineBreakMode = .byTruncatingMiddle
        textField.cell?.usesSingleLineMode = true
        textField.maximumNumberOfLines = 1
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.textField = textField
        context.coordinator.baseText = baseText
        context.coordinator.startObserving()
        return textField
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.textField = nsView
        if context.coordinator.baseText != baseText {
            context.coordinator.hoverText = nil
        }
        context.coordinator.baseText = baseText
        if context.coordinator.hoverText == nil {
            nsView.stringValue = baseText
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var textField: NSTextField?
        var baseText = ""
        var hoverText: String?
        private var isObserving = false

        deinit {
            if isObserving {
                NotificationCenter.default.removeObserver(self)
            }
        }

        func startObserving() {
            guard !isObserving else { return }
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(hoverTextDidChange(_:)),
                name: .diskSpaceAnalyzerHoverTextDidChange,
                object: nil
            )
            isObserving = true
        }

        @objc private func hoverTextDidChange(_ notification: Notification) {
            hoverText = notification.object as? String
            textField?.stringValue = hoverText ?? baseText
        }
    }
}

struct TreemapView: View {
    @EnvironmentObject private var model: DiskAnalyzerModel
    let root: DiskItem

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let layout = TreemapLayout(
                displayMode: model.displayMode,
                minimumTilePixels: model.minimumTilePixels
            ).layout(for: root, in: rect)

            TreemapCanvasView(
                tiles: layout.tiles,
                hitTree: layout.hitTree,
                rootSize: max(root.size, 1),
                rootURL: root.url,
                palette: model.selectedPalette,
                showInfo: model.showInfo(for:),
                moveToTrash: model.moveToTrash(_:)
            )
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

private struct TreemapCanvasView: NSViewRepresentable {
    let tiles: [TreemapTile]
    let hitTree: TreemapHitTree?
    let rootSize: Int64
    let rootURL: URL
    let palette: ColorPalette
    let showInfo: (DiskItem) -> Void
    let moveToTrash: (URL) -> Void

    func makeNSView(context: Context) -> TreemapCanvasNSView {
        TreemapCanvasNSView()
    }

    func updateNSView(_ nsView: TreemapCanvasNSView, context: Context) {
        nsView.tiles = tiles
        nsView.hitTree = hitTree
        nsView.rootSize = rootSize
        nsView.rootURL = rootURL
        nsView.palette = palette
        nsView.showInfo = showInfo
        nsView.moveToTrash = moveToTrash
        nsView.needsDisplay = true
    }
}

private struct RenderSignature: Equatable {
    let boundsSize: CGSize
    let tileCount: Int
    let firstTileID: UUID?
    let lastTileID: UUID?
    let paletteID: String
}

private final class TreemapCanvasNSView: NSView {
    var tiles: [TreemapTile] = [] {
        didSet {
            hoveredTile = nil
        }
    }
    var hitTree: TreemapHitTree? {
        didSet {
            hoveredTile = nil
        }
    }
    var rootSize: Int64 = 1
    var rootURL: URL?
    var palette: ColorPalette = .balanced
    var showInfo: ((DiskItem) -> Void)?
    var moveToTrash: ((URL) -> Void)?

    private var hoveredTile: TreemapTile?
    private var renderedImage: CGImage?
    private var renderedSignature: RenderSignature?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let signature = RenderSignature(
            boundsSize: bounds.size,
            tileCount: tiles.count,
            firstTileID: tiles.first?.id,
            lastTileID: tiles.last?.id,
            paletteID: palette.id
        )

        if renderedSignature != signature {
            renderedImage = renderBaseImage()
            renderedSignature = signature
        }

        if let renderedImage, let context = NSGraphicsContext.current?.cgContext {
            context.draw(renderedImage, in: bounds)
        }

        if let hoveredTile {
            drawHighlight(for: hoveredTile)
        }
    }

    private func renderBaseImage() -> CGImage? {
        let width = max(Int(bounds.width.rounded(.up)), 1)
        let height = max(Int(bounds.height.rounded(.up)), 1)
        guard let bitmap = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        let graphicsContext = NSGraphicsContext(cgContext: bitmap, flipped: true)
        NSGraphicsContext.current = graphicsContext
        NSColor.controlBackgroundColor.setFill()
        CGRect(origin: .zero, size: bounds.size).fill()
        for tile in tiles {
            drawTile(tile)
        }
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.makeImage()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let tile = tile(at: point) else { return nil }

        let menu = NSMenu()
        menu.addItem(menuItem("Get Info", action: #selector(showInfoAction(_:)), payload: MenuPayload(item: tile.item)))
        menu.addItem(menuItem("Copy Path", action: #selector(copyPathAction(_:)), payload: MenuPayload(item: tile.item)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Move This Item to Trash", action: #selector(moveToTrashAction(_:)), payload: MenuPayload(url: tile.item.url)))

        if let parent = ancestorURL(for: tile.item.url, levelsUp: 1) {
            menu.addItem(menuItem("Move Parent Folder to Trash", action: #selector(moveToTrashAction(_:)), payload: MenuPayload(url: parent)))
        }

        if let grandparent = ancestorURL(for: tile.item.url, levelsUp: 2) {
            menu.addItem(menuItem("Move Parent's Parent Folder to Trash", action: #selector(moveToTrashAction(_:)), payload: MenuPayload(url: grandparent)))
        }

        return menu
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea(_:))
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
            owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let tile = tile(at: point)
        if hoveredTile?.id != tile?.id {
            let previousTile = hoveredTile
            hoveredTile = tile
            postHoverText(for: tile)
            invalidateHighlight(for: previousTile)
            invalidateHighlight(for: tile)
        }
    }

    override func mouseExited(with event: NSEvent) {
        let previousTile = hoveredTile
        hoveredTile = nil
        postHoverText(for: nil)
        invalidateHighlight(for: previousTile)
    }

    private func drawTile(_ tile: TreemapTile) {
        let rect = tile.rect.integral
        guard rect.width > 0, rect.height > 0 else { return }

        let baseColor = nsColor(for: tile.colorURL)
        let lightColor = baseColor.blended(withFraction: 0.24, of: .white) ?? baseColor
        let darkColor = baseColor.blended(withFraction: 0.30, of: .black) ?? baseColor

        NSGradient(colors: [lightColor, baseColor, darkColor])?.draw(in: rect, angle: -45)
        NSGradient(colors: [
            NSColor.white.withAlphaComponent(0.30),
            NSColor.white.withAlphaComponent(0.06),
            NSColor.clear
        ])?.draw(in: rect, angle: 45)
        NSGradient(colors: [
            NSColor.clear,
            NSColor.black.withAlphaComponent(0.12),
            NSColor.black.withAlphaComponent(0.28)
        ])?.draw(in: rect, angle: -45)

        NSColor.white.withAlphaComponent(0.35).setStroke()
        let borderPath = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
        borderPath.lineWidth = 0.7
        borderPath.stroke()

        if shouldDrawLabel(in: rect) {
            drawLabel(for: tile, in: rect)
        }
    }

    private func drawHighlight(for tile: TreemapTile) {
        for frame in tile.ancestors.dropFirst() {
            let inset = CGFloat(frame.depth % 4) * 1.5 + 1
            let rect = frame.rect.insetBy(dx: inset, dy: inset)
            NSColor.white.withAlphaComponent(0.92).setStroke()
            let path = NSBezierPath(rect: rect)
            path.lineWidth = max(2.0, 5.0 - CGFloat(frame.depth) * 0.25)
            path.stroke()

            NSColor.black.withAlphaComponent(0.40).setStroke()
            let shadowPath = NSBezierPath(rect: rect.insetBy(dx: -1, dy: -1))
            shadowPath.lineWidth = 1
            shadowPath.stroke()
        }

        NSColor.white.setStroke()
        let filePath = NSBezierPath(rect: tile.rect.insetBy(dx: 0.5, dy: 0.5))
        filePath.lineWidth = 2
        filePath.stroke()
    }

    private func invalidateHighlight(for tile: TreemapTile?) {
        guard let tile else { return }

        for frame in tile.ancestors.dropFirst() {
            let inset = CGFloat(frame.depth % 4) * 1.5 + 1
            let rect = frame.rect.insetBy(dx: inset, dy: inset).insetBy(dx: -8, dy: -8)
            setNeedsDisplay(rect)
        }

        setNeedsDisplay(tile.rect.insetBy(dx: -4, dy: -4))
    }

    private func drawLabel(for tile: TreemapTile, in rect: CGRect) {
        let relativeSize = Double(tile.item.size) / Double(max(rootSize, 1))
        let title = tile.item.displayName as NSString
        let detail = "\(tile.item.size.formattedByteCount) • \(relativeSize.formatted(.percent.precision(.fractionLength(1))))" as NSString

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowOffset = NSSize(width: 0, height: 1)
        shadow.shadowBlurRadius = 1

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: tile.item.isDirectory ? NSFont.boldSystemFont(ofSize: 11) : NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        let detailAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9),
            .foregroundColor: NSColor.white.withAlphaComponent(0.84),
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        let textRect = rect.insetBy(dx: 4, dy: 3)
        title.draw(in: CGRect(x: textRect.minX, y: textRect.minY, width: textRect.width, height: 14), withAttributes: titleAttributes)

        if rect.height > 38 {
            detail.draw(in: CGRect(x: textRect.minX, y: textRect.minY + 14, width: textRect.width, height: 12), withAttributes: detailAttributes)
        }
    }

    private func shouldDrawLabel(in rect: CGRect) -> Bool {
        rect.width >= 72 && rect.height >= 26
    }

    private func nsColor(for url: URL) -> NSColor {
        let color = NSColor(palette.color(for: url))
        return color.usingColorSpace(.deviceRGB) ?? color
    }

    private func tile(at point: CGPoint) -> TreemapTile? {
        hitTree?.tile(at: point)
    }

    private func postHoverText(for tile: TreemapTile?) {
        let text = tile.map { "\($0.item.url.path) - \($0.item.size.formattedByteCount)" }
        NotificationCenter.default.post(name: .diskSpaceAnalyzerHoverTextDidChange, object: text)
    }

    private func menuItem(_ title: String, action: Selector, payload: MenuPayload) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = payload
        return item
    }

    @objc private func showInfoAction(_ sender: NSMenuItem) {
        guard let item = (sender.representedObject as? MenuPayload)?.item else { return }
        showInfo?(item)
    }

    @objc private func copyPathAction(_ sender: NSMenuItem) {
        guard let item = (sender.representedObject as? MenuPayload)?.item else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }

    @objc private func moveToTrashAction(_ sender: NSMenuItem) {
        guard let url = (sender.representedObject as? MenuPayload)?.url else { return }
        moveToTrash?(url)
    }

    private func ancestorURL(for url: URL, levelsUp: Int) -> URL? {
        guard levelsUp > 0, let rootURL else { return nil }

        var candidate = url
        for _ in 0..<levelsUp {
            let parent = candidate.deletingLastPathComponent()
            guard parent.path != candidate.path else { return nil }
            candidate = parent
        }

        guard candidate.path == rootURL.path || candidate.path.hasPrefix(rootURL.path + "/") else {
            return nil
        }

        return candidate.path == url.path ? nil : candidate
    }
}

private extension Notification.Name {
    static let diskSpaceAnalyzerHoverTextDidChange = Notification.Name("diskSpaceAnalyzerHoverTextDidChange")
}

private final class MenuPayload: NSObject {
    let item: DiskItem?
    let url: URL?

    init(item: DiskItem) {
        self.item = item
        self.url = nil
    }

    init(url: URL) {
        self.item = nil
        self.url = url
    }
}

private struct FileInfoView: View {
    @Environment(\.dismiss) private var dismiss
    let item: DiskItem
    @State private var md5Sum: String?
    @State private var md5Error: String?
    @State private var isCalculatingMD5 = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: item.isDirectory ? "folder" : "doc")
                    .font(.title2)
                Text(item.displayName)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                infoRow("Kind", item.isDirectory ? "Folder" : "File")
                infoRow("Size", item.size.formattedByteCount)
                infoRow("Path", item.url.path)

                if item.isDirectory {
                    infoRow("Contained files", "\(item.fileCount)")
                    infoRow("Contained folders", "\(max(item.directoryCount - 1, 0))")
                } else if let md5Sum {
                    infoRow("MD5", md5Sum)
                } else if let md5Error {
                    infoRow("MD5", md5Error)
                }
            }

            HStack {
                if !item.isDirectory {
                    Button {
                        calculateMD5()
                    } label: {
                        if isCalculatingMD5 {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Get MD5 Sum")
                        }
                    }
                    .disabled(isCalculatingMD5)
                }

                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
                .truncationMode(.middle)
        }
    }

    private func calculateMD5() {
        isCalculatingMD5 = true
        md5Error = nil

        Task {
            do {
                let digest = try await Task.detached(priority: .userInitiated) {
                    try MD5Calculator.md5(for: item.url)
                }.value
                md5Sum = digest
            } catch {
                md5Error = error.localizedDescription
            }
            isCalculatingMD5 = false
        }
    }
}

private enum MD5Calculator {
    static func md5(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        var hasher = Insecure.MD5()
        while autoreleasepool(invoking: {
            let data = handle.readData(ofLength: 1024 * 1024)
            guard !data.isEmpty else {
                return false
            }
            hasher.update(data: data)
            return true
        }) {}

        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
