import Foundation

// MARK: - Pending Settings Storage

/// Changes staged in Preferences until the user applies or cancels them.
///
/// Preference panes read through this type so a staged edit stays visible when the user moves
/// between panes. Each Preferences window or tab owns one instance. Posts `.pendingSettingsDidChange`
/// (with itself as the object) whenever the staged set changes; `SettingsStore` announces applied values.
final class PendingSettings {
    private enum Change {
        case set(Any)
        case remove
    }

    let settingsStore: SettingsStoreProtocol
    private var pendingChanges: [String: Change] = [:]

    init(settingsStore: SettingsStoreProtocol = SettingsStore.shared) {
        self.settingsStore = settingsStore
    }

    /// Stages a value. `nil` stages the removal of the stored value.
    func setValue(_ value: Any?, forKey key: String) {
        pendingChanges[key] = value.map { .set($0) } ?? .remove
        notifyChanged()
    }

    /// Stages the removal of the stored value, returning the setting to its default.
    func removeValue(forKey key: String) {
        setValue(nil, forKey: key)
    }

    /// The staged value, or `nil` when nothing (or a removal) is staged.
    func getValue(forKey key: String) -> Any? {
        guard case .set(let value)? = pendingChanges[key] else { return nil }
        return value
    }

    /// The value the setting will have after Apply.
    func effectiveValue(forKey key: String) -> Any? {
        switch pendingChanges[key] {
        case .set(let value): return value
        case .remove: return nil
        case nil: return settingsStore.value(forKey: key)
        }
    }

    func bool(for key: UserDefaults.Keys) -> Bool {
        effectiveValue(forKey: key.rawValue) as? Bool ?? key.defaultBoolValue
    }

    func string(for key: UserDefaults.Keys) -> String? {
        effectiveValue(forKey: key.rawValue) as? String
    }

    func int(for key: UserDefaults.Keys) -> Int? {
        effectiveValue(forKey: key.rawValue) as? Int
    }

    func applyChanges() {
        let changes = pendingChanges
        pendingChanges.removeAll()
        settingsStore.performBatchUpdates {
            for (key, change) in changes {
                switch change {
                case .set(let value): settingsStore.setValue(value, forKey: key)
                case .remove: settingsStore.removeValue(forKey: key)
                }
            }
        }
        notifyChanged()
    }

    func cancelChanges() {
        guard hasChanges() else { return }
        pendingChanges.removeAll()
        notifyChanged()
    }

    func hasChanges() -> Bool {
        !pendingChanges.isEmpty
    }

    private func notifyChanged() {
        NotificationCenter.default.post(name: .pendingSettingsDidChange, object: self)
    }
}
