---
name: waaldeck-release-verify
description: >-
  Use this skill when packaging WaalDeck.app and .dmg, installing into /Applications,
  verifying Finder-minimal environment compatibility, or benchmarking memory/startup.
---

# WaalDeck Release & Verification Runbook

Use this procedure to verify release artifacts without Xcode:

## 1. Verify Codebase Before Packaging
Run the full unit + integration suite:
```bash
make verify
```
Confirm exit code `0`, `UNIT_TESTS_PASSED`, `WAVE_N4_VERIFY_PASSED`, and `WAVE_N5_VERIFY_PASSED`.

## 2. Build Release `.app`, `.dmg`, and Install
Confirm WaalDeck is closed (`pgrep -x WaalDeck` prints nothing); if it is running, ask the user to close it first. Then run [package-mac.sh](../../../native/scripts/package-mac.sh):
```bash
make install
```
Confirm `hdiutil verify` reports `VALID` and both `native/dist/WaalDeck.app` and `native/dist/WaalDeck-0.1.0-arm64.dmg` exist.

## 3. Validate Bundle Metadata, Signature & Finder Environment
Verify `Info.plist`, ad-hoc `codesign`, and stripped Finder-like environment execution (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`):
```bash
plutil -lint /Applications/WaalDeck.app/Contents/Info.plist
codesign --verify --deep --strict /Applications/WaalDeck.app
env -i HOME="$HOME" USER="$USER" LOGNAME="$USER" SHELL=/bin/zsh TMPDIR=/tmp PATH="/usr/bin:/bin:/usr/sbin:/sbin" native/.build/debug/WaalDeckVerify
```

## 4. Measure Startup & RAM Footprint
Run [benchmark-ram.sh](../../../native/scripts/benchmark-ram.sh) (backs up and restores `~/Library/Application Support/WaalDeck/waaldeck-config.json` automatically):
```bash
make benchmark
```
