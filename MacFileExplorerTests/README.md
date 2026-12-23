# MacFileExplorer Tests

The suite runs with Swift Package Manager through the root `Package.swift`. The Xcode project has no test target, and does not need one.

```bash
./run-tests.sh                                   # everything
./run-tests.sh --enable-code-coverage            # with coverage
swift test --filter TerminalLiveShellTests       # one class
swift test --sanitize=thread --filter PTYSession # with the thread sanitizer
```

New files in this folder are picked up automatically. `AppDelegate.swift` is excluded from the package, so it cannot be tested here.

## What is where

| Area | Test files |
|------|------------|
| File browser | `FileBrowser*Tests.swift`, `NavigationManagerTests.swift` |
| File model | `FileItemTests.swift`, `ModelTests.swift` |
| File operations | `FileOperation*Tests.swift`, `FileCopyMoveDialogTests.swift` |
| Settings | `SettingsStoreTests.swift`, `NewSettingsViewControllerTests.swift` |
| Permissions, colours, monitoring | `PermissionsManagerTests.swift`, `ColorManagerAndMonitorTests.swift` |
| Preview | `TextPreviewHandlerTests.swift` |
| Storage analyzer | `StorageAnalyzerEngineTests.swift` |
| Symlink and file-identity safety | `SecurityIntegrationTests.swift` |
| Terminal | `TerminalViewControllerTests.swift` (parsing and state), `TerminalLiveShellTests.swift` (a real zsh), `PTYSessionTests.swift`, `TerminalVisibilityCoordinatorTests.swift` |
| Toolbar | `ToolbarViewControllerTests.swift` |

Shared mocks are in `Support/`.

## Writing tests

- Use `MockSettingsStore` rather than live `UserDefaults`, and a unique temporary folder rather than the home folder. Remove it in `tearDown`.
- Wait for a condition with a deadline. Fixed sleeps are slow on a fast machine and flaky on a busy one.
- Assert the outcome, not only that nothing crashed.
- CI fails if line coverage drops below the floor in `.github/workflows/ci.yml`. Raise the floor when coverage grows.
