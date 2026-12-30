# WaalDeck — Project Agent Instructions

Native macOS terminal & local-server manager (`SwiftUI` + `AppKit` + `SwiftTerm`).

## Architecture & Module Boundaries
- `native/Sources/WaalDeckCore/`: Core domain, POSIX `openpty` PTY engine (`PtyManager`, `PtyManager+Lifecycle`, `PtyManager+Streaming`, `PtyManagedSession`, `PtyStreamParser`, `PtySession`), `ZshIntegration`, `ShellEnv`, `ConfigStore`, `ServerColorGenerator`, `ProcessTree`, `PortMonitor`, `ResourceMonitor`.
  - Keep `WaalDeckCore` strictly UI-agnostic: never `import SwiftUI` or `AppKit` here.
- `native/Sources/WaalDeck/`: macOS app target (`WaalDeckApp`, `WorkspaceStore`, `TerminalViewRegistry`, `TerminalPaneView` / `TerminalPaneHeaderView` / `TerminalPaneBars`, `TerminalGridView`, `SidebarView` / `SidebarDragSupport`, `TopBarView`, `TrayController`, `NotificationManager`, `ServerBadges`, `ServerColors`, sheets).
- `native/Sources/WaalDeckVerify/`: Automated unit (`--unit`) and integration test harness.

## Toolchain & Sandbox Constraints
- Built with Apple **Command Line Tools** + **Swift Package Manager** (`macOS 14+`, `swift-tools-version: 5.9`); full Xcode (`xcodebuild`) and `XCTest` are not installed.
- Never run `xcodebuild` or add `XCTest` targets; add fast unit tests and integration assertions in `WaalDeckVerify`.
- Use the root `Makefile` for standard commands:
  - `make test-unit` — fast logic/parser/config checks (`WaalDeckVerify --unit`, no PTYs or servers)
  - `make verify` — full unit + PTY/port/crash/resource integration suite
  - `make build` — release build
  - `make package` — create `native/dist/WaalDeck.app` & `.dmg`
  - `make install` — package and install `/Applications/WaalDeck.app`
  - `make benchmark` — measure startup and RAM of installed `.app`

## Safety & Invariants
- Never mutate or overwrite the user's live workspace config at `~/Library/Application Support/WaalDeck/waaldeck-config.json` in tests or scripts without backing up and restoring it cleanly (as `native/scripts/benchmark-ram.sh` does). Tests in `WaalDeckVerify` must always use `FileManager.default.temporaryDirectory`.
- Keep `waaldeck-config.json` JSON keys backward-compatible with `ConfigStore.normalize`.
- Preserve unique card accent colors via `ServerColorGenerator` when creating, editing, saving (`WorkspaceStore.saveServer`), or merging (`ConfigStore.mergeConfig`) servers.
- Never remove `build/icon.icns` or `build/icon.png` (required by `native/scripts/package-mac.sh`).

## Definition of Done
- Before claiming any Swift code edit is complete, run `make test-unit` and `make verify` and confirm exit code `0` with zero compiler warnings.
- After UI or packaging changes, re-run `make install` if `/Applications/WaalDeck.app` needs to stay current.
