import AppKit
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

                Button {
                    model.cancelScan()
                } label: {
                    Label("Cancel", systemImage: "xmark.circle")
                }
                .disabled(!model.isScanning)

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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ScanningOverlay: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: model.progress.fraction)
                .progressViewStyle(.linear)
                .frame(width: 360)

            Text("\(model.progress.scannedItems) of \(model.progress.totalItems) items")
                .font(.headline)

            Text(model.progress.currentPath)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 440)
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(radius: 12)
    }
}

private struct StatusBar: View {
    @EnvironmentObject private var model: DiskAnalyzerModel

    var body: some View {
        HStack(spacing: 12) {
            Text(model.status)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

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

struct TreemapView: View {
    @EnvironmentObject private var model: DiskAnalyzerModel
    let root: DiskItem

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let tiles = TreemapLayout(displayMode: model.displayMode).tiles(for: root, in: rect)

            ZStack(alignment: .topLeading) {
                ForEach(tiles) { tile in
                    TreemapTileView(tile: tile, rootSize: max(root.size, 1), palette: model.selectedPalette)
                        .position(x: tile.rect.midX, y: tile.rect.midY)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

private struct TreemapTileView: View {
    @EnvironmentObject private var model: DiskAnalyzerModel
    let tile: TreemapTile
    let rootSize: Int64
    let palette: ColorPalette

    var body: some View {
        let item = tile.item
        let rect = tile.rect.integral
        let relativeSize = Double(item.size) / Double(rootSize)
        let baseColor = palette.color(for: tile.colorURL)

        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(tileGradient(baseColor: baseColor))

            Rectangle()
                .fill(edgeHighlight)
                .blendMode(.screen)

            Rectangle()
                .fill(edgeShadow)
                .blendMode(.multiply)

            Rectangle()
                .strokeBorder(borderColor(for: item), lineWidth: item.isDirectory ? 1.2 : 0.7)

            if shouldShowLabel(in: rect) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName)
                        .font(item.isDirectory ? .caption.weight(.semibold) : .caption2)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if rect.height > 34 {
                        Text("\(item.size.formattedByteCount) • \(relativeSize.formatted(.percent.precision(.fractionLength(1))))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(4)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 1, x: 0, y: 1)
            }
        }
        .frame(width: max(rect.width, 0), height: max(rect.height, 0))
        .contentShape(Rectangle())
        .contextMenu {
            Button {
                model.showInfo(for: item)
            } label: {
                Label("Get Info", systemImage: "info.circle")
            }

            Divider()

            Button(role: .destructive) {
                model.moveToTrash(item.url)
            } label: {
                Label("Move This Item to Trash", systemImage: "trash")
            }

            if let parent = ancestorURL(for: item.url, levelsUp: 1) {
                Button(role: .destructive) {
                    model.moveToTrash(parent)
                } label: {
                    Label("Move Parent Folder to Trash", systemImage: "folder.badge.minus")
                }
            }

            if let grandparent = ancestorURL(for: item.url, levelsUp: 2) {
                Button(role: .destructive) {
                    model.moveToTrash(grandparent)
                } label: {
                    Label("Move Parent's Parent Folder to Trash", systemImage: "folder.badge.minus")
                }
            }
        }
        .help("\(item.url.path)\n\(item.size.formattedByteCount)")
    }

    private func shouldShowLabel(in rect: CGRect) -> Bool {
        rect.width >= 62 && rect.height >= 24
    }

    private func tileGradient(baseColor: Color) -> LinearGradient {
        LinearGradient(
            colors: [
                baseColor.opacity(0.98),
                baseColor.opacity(0.78),
                Color.black.opacity(0.18)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var edgeHighlight: LinearGradient {
        LinearGradient(
            colors: [
                Color.white.opacity(0.36),
                Color.white.opacity(0.10),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .center
        )
    }

    private var edgeShadow: LinearGradient {
        LinearGradient(
            colors: [
                Color.clear,
                Color.black.opacity(0.12),
                Color.black.opacity(0.30)
            ],
            startPoint: .center,
            endPoint: .bottomTrailing
        )
    }

    private func borderColor(for item: DiskItem) -> Color {
        item.isDirectory ? Color.white.opacity(0.55) : Color.white.opacity(0.38)
    }

    private func ancestorURL(for url: URL, levelsUp: Int) -> URL? {
        guard levelsUp > 0, let rootURL = model.rootItem?.url else { return nil }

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

private struct FileInfoView: View {
    @Environment(\.dismiss) private var dismiss
    let item: DiskItem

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
                }
            }

            HStack {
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
}
