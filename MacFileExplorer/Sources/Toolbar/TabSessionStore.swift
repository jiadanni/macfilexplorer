import Foundation

/// The folders open in tabs, for "Restore tabs on reopen".
struct TabSession: Codable, Equatable {
    var paths: [String]
    var selectedIndex: Int
}

/// Keeps the last session apart from the exportable settings, because it lists private folders.
struct TabSessionStore {
    private static let key = "tabSession"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func save(_ session: TabSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// The saved session without folders that have since gone, or nil if nothing is left.
    func load() -> TabSession? {
        guard let data = defaults.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(TabSession.self, from: data) else { return nil }
        let selectedPath = saved.paths.safe(at: saved.selectedIndex)
        let paths = saved.paths.filter { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
        guard !paths.isEmpty else { return nil }
        return TabSession(paths: paths, selectedIndex: selectedPath.flatMap { paths.firstIndex(of: $0) } ?? 0)
    }
}
