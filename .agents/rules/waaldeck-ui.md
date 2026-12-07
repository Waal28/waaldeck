# WaalDeck UI Rules

Apply when editing files in `native/Sources/WaalDeck/`.

- Isolate observable state in `@MainActor` `WorkspaceStore`; forward background callbacks from `PtyManager` / `PortMonitor` / `ResourceMonitor` onto `@MainActor` before mutating `@Published` properties.
- Always reuse `SwiftTerm.TerminalView` instances stored in `TerminalViewRegistry` across `grid2x2`, `auto`, and `tabs` layout switches so scrollback and PTY focus are never lost.
- Reuse shared formatting and badge views in `ServerBadges.swift` (`ServerFormatters`, `PortBadgeButton`) and `ServerColors.swift` instead of duplicating status/port pill styling across views.
- Keep SwiftUI views modular: split large toolbars, headers, or sheets once a view file grows past ~250–300 lines.
- Keep `NotificationManager` guarded with `Bundle.main.bundleIdentifier != nil` before touching `UNUserNotificationCenter` so unbundled `swift run WaalDeck` launches never throw `NSInternalInconsistencyException`.
