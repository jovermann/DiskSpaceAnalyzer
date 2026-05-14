import Foundation
import SwiftUI

struct DiskItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let size: Int64
    let isDirectory: Bool
    let children: [DiskItem]

    var displayName: String {
        name.isEmpty ? url.path : name
    }

    var fileCount: Int {
        if children.isEmpty {
            return isDirectory ? 0 : 1
        }
        return children.reduce(0) { $0 + $1.fileCount }
    }

    var directoryCount: Int {
        let descendants = children.reduce(0) { $0 + $1.directoryCount }
        return descendants + (isDirectory ? 1 : 0)
    }
}

struct ScanProgress: Equatable {
    var scannedItems: Int = 0
    var totalItems: Int = 0
    var currentPath: String = ""

    var fraction: Double {
        guard totalItems > 0 else { return 0 }
        return min(Double(scannedItems) / Double(totalItems), 1)
    }
}

enum TreemapDisplayMode: String, CaseIterable, Identifiable {
    case files
    case directoriesAndFiles
    case directories

    var id: String { rawValue }

    var name: String {
        switch self {
        case .files:
            return "Files"
        case .directoriesAndFiles:
            return "Dirs and Files"
        case .directories:
            return "Dirs"
        }
    }
}

extension Int64 {
    var formattedByteCount: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

enum ColorPalette: String, CaseIterable, Identifiable {
    case balanced
    case classic
    case citrus
    case ocean
    case graphite

    var id: String { rawValue }

    var name: String {
        switch self {
        case .balanced:
            return "Balanced"
        case .classic:
            return "Classic"
        case .citrus:
            return "Citrus"
        case .ocean:
            return "Ocean"
        case .graphite:
            return "Graphite"
        }
    }

    var colors: [Color] {
        switch self {
        case .balanced:
            return [
                Color(red: 0.19, green: 0.48, blue: 0.86),
                Color(red: 0.12, green: 0.62, blue: 0.46),
                Color(red: 0.85, green: 0.38, blue: 0.16),
                Color(red: 0.57, green: 0.36, blue: 0.82),
                Color(red: 0.80, green: 0.23, blue: 0.34),
                Color(red: 0.27, green: 0.58, blue: 0.67),
                Color(red: 0.67, green: 0.49, blue: 0.18),
                Color(red: 0.34, green: 0.54, blue: 0.25)
            ]
        case .classic:
            return [
                Color(red: 0.12, green: 0.42, blue: 0.78),
                Color(red: 0.78, green: 0.20, blue: 0.28),
                Color(red: 0.18, green: 0.58, blue: 0.24),
                Color(red: 0.91, green: 0.62, blue: 0.17),
                Color(red: 0.44, green: 0.28, blue: 0.72),
                Color(red: 0.10, green: 0.62, blue: 0.66)
            ]
        case .citrus:
            return [
                Color(red: 0.96, green: 0.66, blue: 0.18),
                Color(red: 0.23, green: 0.62, blue: 0.25),
                Color(red: 0.89, green: 0.30, blue: 0.20),
                Color(red: 0.97, green: 0.82, blue: 0.24),
                Color(red: 0.11, green: 0.55, blue: 0.50),
                Color(red: 0.62, green: 0.42, blue: 0.18)
            ]
        case .ocean:
            return [
                Color(red: 0.05, green: 0.39, blue: 0.73),
                Color(red: 0.00, green: 0.58, blue: 0.72),
                Color(red: 0.24, green: 0.70, blue: 0.58),
                Color(red: 0.39, green: 0.50, blue: 0.86),
                Color(red: 0.18, green: 0.66, blue: 0.90),
                Color(red: 0.08, green: 0.47, blue: 0.50)
            ]
        case .graphite:
            return [
                Color(red: 0.36, green: 0.41, blue: 0.46),
                Color(red: 0.56, green: 0.39, blue: 0.33),
                Color(red: 0.42, green: 0.53, blue: 0.38),
                Color(red: 0.48, green: 0.44, blue: 0.58),
                Color(red: 0.62, green: 0.52, blue: 0.34),
                Color(red: 0.32, green: 0.52, blue: 0.56)
            ]
        }
    }

    func color(for url: URL) -> Color {
        let value = abs(url.pathExtension.lowercased().hashValue ^ url.lastPathComponent.hashValue)
        return colors[value % colors.count]
    }
}

extension ColorPalette {
    static var toolbarPreview: [Color] {
        [
            Color(red: 0.19, green: 0.48, blue: 0.86),
            Color(red: 0.12, green: 0.62, blue: 0.46),
            Color(red: 0.85, green: 0.38, blue: 0.16)
        ]
    }
}
