# WaalDeckCore Rules

Apply when editing files in `native/Sources/WaalDeckCore/`.

- Keep all files free of `SwiftUI` and `AppKit` imports so core logic compiles and tests headlessly.
- Protect all shared mutable session state inside `PtyManager` with `lock` (`NSLock`), and invoke external callbacks (`onData`, `onStatus`, `onCrash`, `onStarted`) strictly outside locks to avoid deadlocks.
- Preserve Opsi A persistent interactive `zsh` semantics:
  - `stopServer` kills descendant child processes (`SIGTERM` -> `SIGKILL`) and transitions `.running` back to `.shell` without killing the underlying `zsh` PTY.
  - `closeShell` terminates the full process group + descendants + master PTY and transitions to `.stopped`.
- Handle PTY chunk boundaries safely via `PtyStreamParser`: never split multi-byte UTF-8 sequences or partial `\e]777;waaldeck;...\a` OSC sequences across read chunks.
- Guard every `Kill PID` helper against signaling PID `<= 1` or the app's own `ProcessInfo.processInfo.processIdentifier`.
