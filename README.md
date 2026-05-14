# DiskSpaceAnalyzer

A native macOS SwiftUI app for scanning a directory and visualizing disk usage as a treemap.

## Run

```sh
swift run DiskSpaceAnalyzer
```

Scan a directory immediately on startup:

```sh
swift run DiskSpaceAnalyzer -- ~/Downloads
```

For the packaged app, pass a directory through Launch Services:

```sh
open -a /path/to/DiskSpaceAnalyzer.app ~/Downloads
```

Measure treemap file aspect ratios without opening a window:

```sh
swift run DiskSpaceAnalyzer -- --debug-avg-aspect-ratio ~/Downloads
```

## Build a `.app` bundle

```sh
swift build -c release
./Scripts/package-app.sh
open .build/release/DiskSpaceAnalyzer.app
```

The app lets you choose a directory, shows determinate scan progress, renders files and folders by relative size, and provides context-menu actions for item information and moving items, parent folders, or grandparent folders to Trash.
