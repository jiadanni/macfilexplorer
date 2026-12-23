# MacFileExplorer Engineering Conventions

This document consolidates the project's active conventions for dependency injection, state management, naming, settings access, and testing. Historical deep-dive notes are preserved in [archive/](archive/).

## 1. Dependency Injection

- Prefer **constructor injection with protocol abstractions** (`SettingsStoreProtocol`, `PermissionsManaging`, `ColorManaging`) rather than reading `.shared` singletons inside reusable components.
- Default to concrete singletons only at composition boundaries (for example, `init(settings: SettingsStoreProtocol = SettingsStore.shared)`).
- Pass `PendingSettings` explicitly into settings controllers instead of reaching into global mutable state.

## 2. State Management & Single Source of Truth (SSOT)

- Every persisted or cross-view UI state must have a single owner:
  - App preferences & folder colors: `SettingsStore` (staged via `PendingSettings` in preferences UI).
  - Hidden files visibility: `HiddenFilesVisibilityCoordinator`.
  - Terminal panel visibility: `TerminalVisibilityCoordinator`.
  - File browser view/filter/selection/navigation/preview state: the corresponding coordinator under `MacFileExplorer/Sources/FileBrowser/Coordinators/`.
- Never duplicate persisted flags as parallel booleans in view controllers or views.
- Use **delegates** for 1:1 parent↔child or coordinator↔owner communication. Reserve `NotificationCenter` for truly app-wide broadcasts declared in `NotificationNames.swift`, and always remove observers in `deinit` (using weak captures for closure observers).

## 3. Naming Standards

- Use descriptive `camelCase` for properties/methods and `UpperCamelCase` for types.
- Suffix architectural roles consistently:
  - `*Coordinator` for UI/state coordination
  - `*Service` or `*Manager` for domain/system services
  - `*Delegate` for communication protocols (avoid `*Observer`, `*Listener`, or `*Watcher`)
- Delegate properties must be `weak var delegate: <Name>Delegate?`.

## 4. Settings (`SettingsStore`)

- Read and write preferences through the typed properties of an injected `SettingsStoreProtocol` (`store.zoomLevel`, `store.showStatusBar`), never through raw `UserDefaults`.
- `SettingsStore` announces every change to a `UserDefaults.Keys` key exactly once, whether it came from a typed setter, `setValue`, `removeValue`, Apply, import or reset. Do not post your own notification after writing. Wrap several writes in `performBatchUpdates` to announce them together.
- React to a change with the matching `SettingsStoreDelegate` callback, or with `settingsStore(_:didChangeValuesForKeys:)` for keys that have no dedicated one.
- When adding a preference:
  - add the key to `UserDefaults.Keys`, and to `defaultBoolValue` if it is a boolean that defaults to `true`;
  - add its rule to `SettingsPortability.rule(for:)` unless it is a plain exportable boolean. Set `isExportable: false` for anything that reveals visited locations or activity.
- Preference panes subclass `SettingsPaneViewController`, read staged values from `pending`, and only stage edits. Opening a pane must not write to the store.

## 5. Testing & Verification

- Unit tests live in `MacFileExplorerTests/` and run via Swift Package Manager using the root `Package.swift`:
  ```bash
  ./run-tests.sh
  # or directly:
  swift test
  ```
- Measure code coverage with:
  ```bash
  ./run-tests.sh --enable-code-coverage
  ```
- New coordinators, services, and handlers should ship with unit tests using protocol mocks rather than hitting live `UserDefaults` or the user's home directory.
