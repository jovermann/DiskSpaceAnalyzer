import CoreGraphics
import Foundation

struct CommandLineOptions {
    let startupDirectory: URL?
    let debugAspectRatioDirectory: URL?

    static func parse(arguments: [String] = CommandLine.arguments) -> CommandLineOptions {
        var debugDirectory: URL?
        var startupDirectory: URL?
        var index = 1

        while index < arguments.count {
            let argument = arguments[index]

            switch argument {
            case "--debug-avg-aspect-ratio":
                if index + 1 < arguments.count {
                    debugDirectory = URL(fileURLWithPath: NSString(string: arguments[index + 1]).expandingTildeInPath)
                    index += 2
                } else {
                    index += 1
                }
            case "--help", "-h":
                printHelpAndExit()
            default:
                if !argument.hasPrefix("-"), startupDirectory == nil {
                    startupDirectory = URL(fileURLWithPath: NSString(string: argument).expandingTildeInPath)
                }
                index += 1
            }
        }

        return CommandLineOptions(startupDirectory: startupDirectory, debugAspectRatioDirectory: debugDirectory)
    }

    private static func printHelpAndExit() -> Never {
        print("""
        Usage:
          DiskSpaceAnalyzer [directory]
          DiskSpaceAnalyzer --debug-avg-aspect-ratio <directory>

        Options:
          --debug-avg-aspect-ratio  Scan without opening a window, simulate a 1920x1200 treemap, and print file aspect ratio stats.
        """)
        exit(0)
    }
}

enum CommandLineTool {
    static func runDebugAspectRatioAndExit(directory: URL) -> Never {
        let semaphore = DispatchSemaphore(value: 0)

        Task.detached {
            do {
                let scanner = DiskScanner()
                let root = try await scanner.scan(url: directory) { _ in }
                let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1200)
                let tiles = TreemapLayout(displayMode: .files).tiles(for: root, in: bounds)
                let fileTiles = tiles.filter { !$0.item.isDirectory && $0.rect.width > 0 && $0.rect.height > 0 }
                let ratios = fileTiles.map { $0.rect.width / $0.rect.height }
                let normalizedRatios = ratios.map { max($0, 1 / $0) }
                let averageRatio = ratios.reduce(0, +) / max(CGFloat(ratios.count), 1)
                let averageNormalizedRatio = normalizedRatios.reduce(0, +) / max(CGFloat(normalizedRatios.count), 1)

                print("directory: \(directory.path)")
                print("files: \(fileTiles.count)")
                print("average_aspect_ratio_width_over_height: \(format(averageRatio))")
                print("average_normalized_aspect_ratio: \(format(averageNormalizedRatio))")

                if let minimum = ratios.min(), let maximum = ratios.max() {
                    print("min_aspect_ratio_width_over_height: \(format(minimum))")
                    print("max_aspect_ratio_width_over_height: \(format(maximum))")
                }
            } catch {
                fputs("DiskSpaceAnalyzer: \(error.localizedDescription)\n", stderr)
            }

            semaphore.signal()
        }

        semaphore.wait()
        exit(0)
    }

    private static func format(_ value: CGFloat) -> String {
        String(format: "%.4f", Double(value))
    }
}
