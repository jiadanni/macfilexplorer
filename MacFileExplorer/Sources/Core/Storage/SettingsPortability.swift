import Foundation

/// Single, validated implementation of settings export and import.
///
/// Every key has a `Rule` describing which values it accepts and whether it leaves the machine.
/// Import only accepts known preference keys with a valid value, so a settings file can neither
/// plant arbitrary `UserDefaults` keys (menu key-equivalents, language, ...) nor overwrite the
/// granted-folder allow-list. Export converts `Data` values to base64 because
/// `JSONSerialization` raises an uncatchable Objective-C exception for them.
enum SettingsPortability {
    private static let dataMarker = "__mfe_data_base64__"

    enum PortabilityError: LocalizedError {
        case invalidFormat
        var errorDescription: String? { "Invalid settings file format" }
    }

    // MARK: Schema

    /// The values a key accepts.
    enum ValueKind {
        case bool
        case integer(ClosedRange<Int>)
        case number(ClosedRange<Double>)
        case string(isValid: (String) -> Bool)
        case data
        case dataOrString(isValid: (String) -> Bool)
        case stringArray
        case boolDictionary
        case stringDictionary

        func accepts(_ value: Any) -> Bool {
            switch self {
            case .bool:
                return SettingsPortability.isBoolean(value)
            case .integer(let range):
                guard let number = SettingsPortability.plainNumber(value), let int = Int(exactly: number) else { return false }
                return range.contains(int)
            case .number(let range):
                guard let number = SettingsPortability.plainNumber(value) else { return false }
                return range.contains(number)
            case .string(let isValid):
                return (value as? String).map(isValid) ?? false
            case .data:
                return value is Data
            case .dataOrString(let isValid):
                return value is Data || (value as? String).map(isValid) ?? false
            case .stringArray:
                return value is [String]
            case .boolDictionary:
                guard let dictionary = value as? [String: Any] else { return false }
                return dictionary.values.allSatisfy(SettingsPortability.isBoolean)
            case .stringDictionary:
                return value is [String: String]
            }
        }
    }

    struct Rule {
        let kind: ValueKind
        /// `false` for keys that reveal where the user has been or what they did. Files written by
        /// earlier versions contain them, so they are still accepted on import.
        var isExportable = true
    }

    /// The rule for `key`, or `nil` for permission state, which is never exported or imported.
    static func rule(for key: UserDefaults.Keys) -> Rule? {
        switch key {
        case .grantedDirectoriesPaths, .grantedDirectoryBookmarks, .grantedDirectoryBookmarksMigrated:
            return nil

        case .folderSortPreferences:
            return Rule(kind: .stringDictionary, isExportable: false)
        case .sidebarFavorites, .favoriteWidgetFolders:
            return Rule(kind: .stringArray, isExportable: false)
        case .storageAnalyzerLastScanPath:
            return Rule(kind: .string(isValid: isAbsolutePath), isExportable: false)
        case .operationMetricsLog:
            return Rule(kind: .data, isExportable: false)

        case .startupFolder:
            return Rule(kind: .string(isValid: isAbsolutePath))
        case .defaultViewMode:
            return Rule(kind: .string { SettingsStore.viewMode(fromStored: $0) != nil })
        case .defaultSortColumn:
            return Rule(kind: .string(isValid: sortColumns.contains))
        case .previewPanePosition:
            return Rule(kind: .string(isValid: ["right", "bottom"].contains))
        case .previewPaneWidth:
            return Rule(kind: .number(100...10_000))
        case .sidebarFixedWidth:
            return Rule(kind: .number(0...10_000))
        case .zoomLevel:
            return Rule(kind: .number(0.5...2.0))
        case .maximumPanes:
            return Rule(kind: .integer(1...8))
        case .sidebarOrder:
            return Rule(kind: .integer(0...1))
        case .accentColor:
            return Rule(kind: .data)
        case .globalFolderColor:
            return Rule(kind: .dataOrString(isValid: isHexColor))
        case .globalFolderColors:
            return Rule(kind: .stringDictionary)
        case .columnVisibility:
            return Rule(kind: .boolDictionary)

        default:
            return Rule(kind: .bool)
        }
    }

    private static let sortColumns: Set<String> = [
        AppConfig.ColumnID.name, AppConfig.ColumnID.size, AppConfig.ColumnID.dateModified,
        AppConfig.ColumnID.dateCreated, AppConfig.ColumnID.type
    ]

    private static func isAbsolutePath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.contains("\0")
    }

    private static func isHexColor(_ hex: String) -> Bool {
        hex.range(of: "^#?[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
    }

    /// `as? Bool` also succeeds for the numbers 0 and 1, so compare the underlying type.
    private static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func plainNumber(_ value: Any) -> Double? {
        guard let number = value as? NSNumber, !isBoolean(value), number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    // MARK: Export

    static func exportData(from store: SettingsStoreProtocol) throws -> Data {
        var snapshot: [String: Any] = [:]
        for key in UserDefaults.Keys.allCases {
            guard let rule = rule(for: key), rule.isExportable,
                  let value = store.value(forKey: key.rawValue), rule.kind.accepts(value) else { continue }
            snapshot[key.rawValue] = (value as? Data).map { [dataMarker: $0.base64EncodedString()] } ?? value
        }
        guard JSONSerialization.isValidJSONObject(snapshot) else { throw PortabilityError.invalidFormat }
        return try JSONSerialization.data(withJSONObject: snapshot, options: [.prettyPrinted, .sortedKeys])
    }

    // MARK: Import

    /// Applies the recognised, valid entries of `data` to `store`, announcing them as one change.
    /// - Returns: the keys that were applied and the keys that were ignored.
    @discardableResult
    static func importData(_ data: Data, into store: SettingsStoreProtocol) throws -> (applied: [String], ignored: [String]) {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PortabilityError.invalidFormat
        }
        var applied: [String] = []
        var ignored: [String] = []

        store.performBatchUpdates {
            for (name, raw) in object.sorted(by: { $0.key < $1.key }) {
                guard let key = UserDefaults.Keys(rawValue: name), let rule = rule(for: key),
                      let value = decoded(raw), rule.kind.accepts(value) else {
                    ignored.append(name)
                    continue
                }
                store.setValue(value, forKey: name)
                applied.append(name)
            }
        }
        return (applied, ignored)
    }

    private static func decoded(_ value: Any) -> Any? {
        guard let dictionary = value as? [String: Any], dictionary.count == 1,
              let encoded = dictionary[dataMarker] as? String else { return value }
        return Data(base64Encoded: encoded)
    }
}
