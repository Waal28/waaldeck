---
name: waaldeck-feature-cycle
description: >-
  Use this skill when adding or refactoring features in WaalDeck across WaalDeckCore,
  WaalDeck SwiftUI views, and WaalDeckVerify tests.
---

# WaalDeck Feature Implementation Cycle

Follow this end-to-end cycle for every new feature or refactor:

## 1. Check Layer Boundaries & Existing Components
- Read [AGENTS.md](../../../AGENTS.md) and the module rules in [waaldeck-core.md](../../rules/waaldeck-core.md) and [waaldeck-ui.md](../../rules/waaldeck-ui.md).
- Put domain models, PTY/shell behavior, config persistence, and system probes in `native/Sources/WaalDeckCore/`.
- Keep SwiftUI views in `native/Sources/WaalDeck/` small; reuse `ServerBadges.swift` and `ServerColors.swift`.

## 2. Add Verification Cases First or Alongside Implementation
- For pure logic (parsing, formatting, `ConfigStore` schema/merge, `PtyStreamParser`, safety checks), add assertions in the `runUnitTests()` path of [main.swift](../../../native/Sources/WaalDeckVerify/main.swift).
- For PTY, child process, port detection, or batch control behavior, add an isolated integration check in `runIntegrationTests()` of [main.swift](../../../native/Sources/WaalDeckVerify/main.swift) using temporary directories and `findFreePort()`.

## 3. Fast Feedback & Full Verification
1. Run fast unit checks while iterating:
   `make test-unit`
2. Run the full verification suite before finishing:
   `make verify`
3. If bundling or desktop UI changed and `/Applications/WaalDeck.app` should be updated, run:
   `make install`
4. Update [README.md](../../../README.md) if user-facing features, targets, or module structure changed.
