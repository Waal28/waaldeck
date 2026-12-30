# WaalDeck UI Rules

Apply when editing files in `native/Sources/WaalDeck/`.

- Isolate observable state in `@MainActor` `WorkspaceStore`; forward background callbacks from `PtyManager` / `PortMonitor` / `ResourceMonitor` onto `@MainActor` before mutating `@Published` properties.
- Always reuse `SwiftTerm.TerminalView` instances stored in `TerminalViewRegistry` across `grid2x2`, `auto`, and `tabs` layout switches so scrollback and PTY focus are never lost.
- Reuse shared formatting and badge views in `ServerBadges.swift` (`ServerFormatters`, `PortBadgeButton`) and `ServerColors.swift` (`ServerColorEditorSection`) instead of duplicating status/port pill styling across views.
- Keep pane headers and pills responsive: apply `.lineLimit(1)` + `.fixedSize(horizontal: true, vertical: false)` on status/metric/port badges, and adapt control layouts with `ViewThatFits(in: .horizontal)` rather than letting headers crush metadata.
- Preserve the zero-RAM virtual standby prompt lifecycle in `TerminalViewRegistry`: show the standby prompt only while `.stopped` with no real PTY output, and clear it via `prepareForLiveSession()` before live output begins.
- Keep the sidebar server list a plain `VStack`, not `LazyVStack`: drag reordering needs the measured frame of every card, and lazy stacks drop off-screen ones, which sends cards to the wrong index.
- Keep per-mouse-move drag values in `SidebarDragState`, observed only by `DraggedCardOffset` and `DropIndicator`; never move them into `SidebarView` `@State`, because re-rendering the sidebar re-lays out the focused terminal header (~150 ms per move).
- Keep SwiftUI views modular: split large toolbars, headers, or sheets once a view file grows past ~250–300 lines.
- Keep `NotificationManager` guarded with `Bundle.main.bundleIdentifier != nil` before touching `UNUserNotificationCenter` so unbundled `swift run WaalDeck` launches never throw `NSInternalInconsistencyException`.
