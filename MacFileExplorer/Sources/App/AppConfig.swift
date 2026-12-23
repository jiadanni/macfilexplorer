import Foundation

enum AppConfig {
    /// Single source of truth for the user-facing application name.
    /// Resolves `CFBundleDisplayName` / `CFBundleName` from Info.plist when bundled,
    /// falling back to `defaultAppName` so future renames only touch one place.
    static let defaultAppName = "MacFileExplorer"
    static var appName: String {
        if let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, !displayName.isEmpty {
            return displayName
        }
        if let bundleName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String, !bundleName.isEmpty, bundleName != "swift-test" && !bundleName.hasSuffix("PackageTests") {
            return bundleName
        }
        return defaultAppName
    }
    static let appSupportDirectoryName = "MacFileExplorer"
    static var settingsExportFileName: String { "\(appName)-Settings.json" }

    static let animationDuration: TimeInterval = 0.2

    enum Limits {
        static let maxSearchHistorySize = 50
        static let maxHistorySize = 100
        static let maxAutoRenameAttempts = 1000
    }

    enum Storage {
        static let maxRecursionDepth = 100
        static let progressBatchSize = 100
    }

    enum Search {
        /// How often the recursive enumerator checks for cancellation.
        static let cancellationCheckInterval = 256
        /// Directory names skipped during recursive search — huge, rarely searched trees.
        static let skippedDirectoryNames: Set<String> = [".git", "node_modules", ".build", "DerivedData", ".Trash"]
        /// Path fragments skipped during recursive search.
        static let skippedPathFragments = ["/Library/Caches/"]
    }

    enum ColumnID {
        static let name = "NameColumn"
        static let size = "SizeColumn"
        static let dateModified = "DateModifiedColumn"
        static let dateCreated = "DateCreatedColumn"
        static let type = "TypeColumn"
        static let tags = "TagsColumn"

        /// Which list columns are shown until the user chooses otherwise.
        static let defaultVisibility: [String: Bool] = [
            name: true, dateModified: true, type: true, size: true, dateCreated: false, tags: false
        ]
    }

    enum Pasteboard {
        static let cutMarkerType = "com.macfileexplorer.cutMarker"
    }

    enum Paths {
        static let volumes = "/Volumes"
        static let applications = "/Applications"
        static let system = "/System"
        static let library = "/Library"
        static let applicationSupport = "/Library/Application Support"
        static let rootCandidates = ["/System", "/Library", "/Users", "/private", "/bin", "/sbin", "/usr", "/var", "/tmp", "/cores", "/dev", "/etc"]
        static let systemPrefixes = ["/System/", "/Library/", "/usr/", "/var/"]
        static let cachePrefixes = ["/Library/Caches/", "/Library/Logs/"]
    }

    enum GoogleDrive {
        static let groupIdentifier = "group.com.google.drive.fs"
        static let legacyVolumePath = "/Volumes/GoogleDrive"
        static let volumeNames = ["GoogleDrive", "Google Drive"]
        static let myDriveComponent = "My Drive"
        
        /// Standard home directory Google Drive path (modern default)
        static var homeDirectoryPath: URL? {
            let home = FileManager.default.homeDirectoryForCurrentUser
            return home.appendingPathComponent("Google Drive")
        }
        
        /// All possible Google Drive root paths to check
        static var possibleRootPaths: [URL] {
            var paths: [URL] = []
            
            // Home directory path (modern default)
            if let homePath = homeDirectoryPath {
                paths.append(homePath)
            }
            
            // Legacy volume mounts
            paths.append(URL(fileURLWithPath: legacyVolumePath))
            paths.append(contentsOf: volumeNames.map { URL(fileURLWithPath: "/Volumes").appendingPathComponent($0) })
            
            return paths
        }
    }

    enum Keychain {
        static let service = "com.macfileexplorer"
        static let grantedDirectoryBookmarksKey = "grantedDirectoryBookmarks"
    }

    enum SettingsKeys {
        static let filterCriteria = "filterCriteria"
        static let searchHistory = "searchHistory"
    }
}
