# Mac File Explorer

A native macOS file explorer application built with Swift that combines the familiar Finder interface with powerful features like split-view tabs, an integrated terminal panel, and Windows Explorer-style list view with multiple columns.

## Features

### 📊 Multiple View Modes
- Windows Explorer-Style multi-column list view with sortable headers
- Columns: Name, Date Modified, Type, Size, Date Created
- Click column headers to sort (ascending/descending)
- Resizable and reorderable columns
- File type descriptions (e.g., "PDF Document", "JPEG Image")

### 🧭 Navigation & Organization
- **Sidebar & Favorites**: Quick access to favorite locations and drives
- **Split View with Tabs**: Browse multiple directories simultaneously
- **Start Dashboard**: Quick actions, recent locations, and storage overview
- **Search**: Built-in search functionality in the toolbar

### 🛠️ File Operations & Management
- Full file operations (Copy, Move, Delete) with progress dialogs
- **File Preview Panel**: Quick look at file contents directly in the app
- Real-time directory monitoring and updates
- **Storage Analyzer**: Visual breakdown of storage usage across drives

### 💻 Integrated Terminal Panel
- Built-in terminal that automatically tracks the current directory
- Toggle visibility with a keyboard shortcut (Cmd + `)
- Tab completion in zsh, with candidates listed above the prompt
- Full command execution support
- Command history navigation

### 🎨 Customization & Settings
- Comprehensive Settings window (Appearance, Context Menu, Terminal, Toolbar, etc.)

## Requirements

- macOS 13.0 or later
- Xcode 16.0 or later
- Swift 5.9 or later

## Building and Testing the Project

### Quick Start

**⚡ Easiest way (using provided script):**
```bash
# Clone the repository
git clone <repository-url>
cd macfilexplorer

# Build in Debug mode and launch the app
./build-and-run.sh
```

The script will:
- ✅ Verify Xcode installation
- 🔨 Build the app in Debug mode (using local `./build` derived data)
- 🚀 Launch the app via `open` so macOS permission prompts behave realistically

**🧪 Running the unit test suite:**
```bash
./run-tests.sh
# or directly via Swift Package Manager:
swift test
# with coverage:
./run-tests.sh --enable-code-coverage
```

**📝 Manual quick start:**

1. **Clone the repository:**
   ```bash
   git clone <repository-url>
   cd macfilexplorer
   ```

2. **Verify Xcode installation:**
   ```bash
   xcodebuild -version
   # Should show Xcode 16.0 or later
   ```

3. **Build and run immediately:**
   ```bash
   # Open in Xcode and run with one command
   open MacFileExplorer.xcodeproj
   # Then press Cmd+R in Xcode to build and run
   ```

   **OR** build from command line:
   ```bash
   xcodebuild -project MacFileExplorer.xcodeproj \
              -scheme MacFileExplorer \
              -configuration Debug \
              build
   ```

4. **Run the test build:**
   ```bash
   # The app is built in DerivedData, run it directly:
   open ~/Library/Developer/Xcode/DerivedData/MacFileExplorer-*/Build/Products/Debug/MacFileExplorer.app
   ```

### Full Build Instructions

#### Option 1: Using Xcode (Recommended for Development)

1. **Clone the repository:**
   ```bash
   git clone <repository-url>
   cd macfilexplorer
   ```

2. **Open the project in Xcode:**
   ```bash
   open MacFileExplorer.xcodeproj
   ```

3. **Configure build settings (if needed):**
   - Select "MacFileExplorer" project in the navigator
   - Select "MacFileExplorer" target
   - Under "Signing & Capabilities", select your development team (or leave as "Sign to Run Locally")

4. **Select build scheme:**
   - Click the scheme selector in the toolbar
   - Choose "MacFileExplorer > My Mac"

5. **Build and run:**
   - Press `Cmd + R` to build and run
   - Or use Product > Run from the menu
   - The app will launch automatically when the build completes

6. **For development & testing:**
   - Press `Cmd + B` to build without running
   - Press `Shift + Cmd + K` to clean the build folder
   - Run unit tests from the command line with `./run-tests.sh` or `swift test` (via the root `Package.swift`)

#### Option 2: Using Command Line

**For Debug Build (Development):**
```bash
# Build for development
xcodebuild -project MacFileExplorer.xcodeproj \
           -scheme MacFileExplorer \
           -configuration Debug \
           -derivedDataPath ./build \
           build

# Launch the built app
open ./build/Build/Products/Debug/MacFileExplorer.app
```

**For Release Build (Production):**
```bash
# Build optimized release version
xcodebuild -project MacFileExplorer.xcodeproj \
           -scheme MacFileExplorer \
           -configuration Release \
           -derivedDataPath ./build \
           clean build

# The built application will be at:
# ./build/Build/Products/Release/MacFileExplorer.app
```

**Install to Applications folder:**
```bash
# Atomic release build and install (supports --install, --sign-identity, --notarize)
./install-release.sh
```

### Build Verification

After building, verify the app works correctly:

1. **Check app launches:**
   - The app window should appear
   - You should see your home directory files

2. **Test Windows Explorer list view:**
   - Verify 5 columns are visible: Name, Date Modified, Type, Size, Date Created
   - Click column headers - they should sort
   - Check for alternating row colors

3. **Test terminal panel:**
   - Press ``Cmd + ` `` - terminal panel should appear at bottom
   - Type `pwd` - should show current directory
   - Terminal should update when you navigate folders

4. **Test tabs:**
   - Press `Cmd + T` - new tab should open
   - Navigate to different directories in each tab

### Installing for Daily Use

**⚡ Easiest way (using provided script):**
```bash
# Run the automated release build and install script
./install-release.sh
```

The script will:
- ✅ Build optimized Release version
- 📦 Show app size
- 📥 Optionally install to /Applications
- 🚀 Optionally launch the app

**📝 Manual installation:**

```bash
# Build release version
xcodebuild -project MacFileExplorer.xcodeproj \
           -scheme MacFileExplorer \
           -configuration Release \
           -derivedDataPath ./build \
           clean build

# Install to Applications
ditto ./build/Build/Products/Release/MacFileExplorer.app /Applications/MacFileExplorer.app

# Launch
open /Applications/MacFileExplorer.app
```

**Add to Dock for quick access:**
- Right-click the app in the Dock while it's running
- Select Options > Keep in Dock

## Usage

### Keyboard Shortcuts

| Shortcut | Action |
|----------|--------|
| `Cmd + T` | New Tab |
| `Cmd + W` | Close Tab |
| `Shift + Cmd + W` | Close Window |
| `Cmd + F` | Find in the current folder |
| `Cmd + [` / `Cmd + ]` | Back / Forward |
| `Shift + Cmd + H` | Go to Home |
| `Shift + Cmd + L` | Go to Downloads |
| `Cmd + K` | Connect to Server |
| `Cmd + 1` / `3` / `4` / `5` | View as List / Icons / Columns / Windows List |
| `Shift + Cmd + .` | Show or Hide Hidden Files |
| `Cmd + P` | Show or Hide Preview Pane |
| ``Cmd + ` `` | Toggle Terminal Panel |
| `Cmd + ,` | Preferences |
| `Cmd + Q` | Quit Application |

Other locations in the Go menu have shortcuts too; choose which appear in Settings > Go Menu.

### Navigation

- **Double-click** a folder to navigate into it
- **Double-click** a file to open it with the default application
- Use the **terminal** to navigate with `cd` commands
- The terminal automatically updates when you navigate in the file browser

## Project Structure

```text
macfilexplorer/
├── Package.swift                          # SwiftPM manifest for unit tests
├── MacFileExplorer.xcodeproj/             # Xcode project (folder-synced Sources + shared scheme)
├── MacFileExplorer/
│   ├── Sources/                           # Swift source modules
│   │   ├── App/                           # Lifecycle (AppDelegate), MainWindow, SplitView
│   │   ├── Core/                          # Models (FileItem), shared services, SettingsStore
│   │   ├── FileBrowser/                   # Coordinators, handlers, data source, and browser UI
│   │   ├── FileCopy/                      # Copy/move dialog, FileOperation, progress UI
│   │   ├── Preview/                       # File preview handlers and preview pane
│   │   ├── Settings/                      # Modular preferences UI and shared settings views
│   │   ├── Sidebar/                       # Locations, drives, and favorites sidebar
│   │   ├── Start/                         # Start dashboard and widgets
│   │   ├── StorageAnalyzer/               # Disk usage analysis and visualization
│   │   ├── Terminal/                      # PTY-backed integrated terminal
│   │   ├── Toolbar/                       # Navigation toolbar and search controls
│   │   └── Utilities/                     # Shared extensions, logging, L10n, error presentation
│   ├── Resources/                         # Assets.xcassets, MainMenu.xib, Help, en.lproj, default-terminal.zshrc
│   └── Supporting Files/                  # Info.plist and MacFileExplorer.entitlements
├── MacFileExplorerTests/                  # Unit and integration test suite
├── docs/                                  # Architecture, conventions, ADRs, and reviews
├── tools/                                 # Project inspection and maintenance helpers (see below)
├── build-and-run.sh                       # Debug build and launch helper
├── run-tests.sh                           # Unit test runner (swift test wrapper)
├── install-release.sh                     # Release build, signing/notarization, and atomic install
├── LICENSE                                # MIT License
└── README.md                              # Project documentation
```

### Maintenance tools

| Script | Purpose |
|--------|---------|
| `tools/inspect_project.rb` | Inspect the Xcode project file (install gems from `tools/Gemfile` first) |
| `tools/remove_missing_files.rb` | Remove references to files that no longer exist from the Xcode project |
| `tools/check_settings.py` | Compare `SettingsStoreProtocol` with `SettingsStore`; run from the repository root |
| `tools/print_bookmarks.swift` | Print bookmark data stored in the app's preferences; read-only |

## Architecture

### Component Overview

- **App**: Manages application lifecycle (`AppDelegate`) and the main window (`MainWindowController`)
- **Core**: Contains domain models, storage mechanisms, and core services (e.g., `FileSystemMonitor`, `ColorManager`, `FileOperationsManager`)
- **FileBrowser**: Displays files and folders, managed by coordinators for navigation, selection, and view modes
- **Sidebar**: Manages navigation locations, local drives, and favorites
- **StorageAnalyzer**: Visualizes disk usage, directory sizes, and storage breakdowns
- **Settings**: Modular preferences for application behavior (Appearance, Terminal, Context Menu, File Operations)
- **Preview**: Provides quick previews for selected files directly within the interface
- **Terminal**: Provides embedded terminal functionality and settings

### Key Technologies

- **AppKit**: Native macOS UI framework
- **NSOutlineView**: Hierarchical file display
- **NSSplitView**: Split view layout management
- **NSTabView**: Tab management
- **Process**: Terminal command execution
- **DispatchSource**: File system monitoring
- **UserDefaults**: Preferences

## Customization

### Modifying the Terminal

Edit `TerminalViewController.swift` to:
- Add custom commands
- Change terminal appearance
- Modify command execution behavior

### Changing the UI Theme

Edit the color constants in:
- `FileBrowserViewController.swift` for the file browser
- `TerminalViewController.swift` for the terminal panel

### Adding New Features

The modular architecture makes it easy to extend:
- Add new view controllers to `SplitViewController`
- Extend `FileItem` for additional file metadata
- Implement new commands in `TerminalViewController`

## Security Considerations

MacFileExplorer runs **unsandboxed with the Hardened Runtime enabled** so it can provide unrestricted file system browsing and an integrated PTY terminal:
- `com.apple.security.app-sandbox` is set to `false` in `MacFileExplorer.entitlements`.
- Access to protected user locations (Desktop, Documents, Downloads, Network Volumes, Removable Volumes, Photos, and Full Disk Access) is governed by macOS Privacy & Security (TCC) prompts and `Info.plist` usage descriptions.
- The built-in terminal stores its own zsh history inside `~/Library/Application Support/MacFileExplorer/terminal/` rather than modifying `~/.zsh_history`.
- For distribution outside local builds, sign with a Developer ID certificate and notarize via `./install-release.sh --sign-identity ... --notarize --notary-profile ...`.

## Troubleshooting

### Build Errors

If you encounter build errors:
1. Clean the build folder: Product > Clean Build Folder (Shift + Cmd + K)
2. Delete derived data: `rm -rf ~/Library/Developer/Xcode/DerivedData`
3. Ensure you're using Xcode 16.0 or later
4. Verify your macOS deployment target is set to 13.0

### Terminal Not Working

If terminal commands fail:
1. Check that the app has necessary permissions
2. Verify that `/bin/zsh` exists on your system
3. Check Console.app for error messages

## Contributing

Contributions are welcome! Areas for improvement:
- Icon view mode refinements
- More terminal features (colors, custom shell selection)
- Additional visual themes

## License

This project is open source and available under the [MIT License](LICENSE).

## Acknowledgments

- Inspired by macOS Finder and KDE Dolphin
- Built with native Apple technologies
- Designed for macOS 13.0+
