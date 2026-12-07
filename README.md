# WaalDeck (macOS Desktop)

Aplikasi desktop macOS native (**SwiftUI + AppKit + SwiftTerm**) untuk mengelola, menjalankan, memantau, dan menghentikan banyak server lokal dari satu jendela terpusat (~4,9 MB app bundle, ~62 MB physical memory footprint idle 5-pane).

## Fitur Utama
- **Multi-Server Grid**: Tampilan **Grid 2×2**, **Auto Grid**, dan **Tabs / Focus Mode** (`SwiftTerm.TerminalView` tetap persisten saat berpindah layout/tab).
- **Persistent Interactive Shell (`zsh`)**: Setiap terminal menjalankan `/bin/zsh -l` asli macOS via POSIX `openpty`. Menekan `Ctrl+C` atau **Stop** menghentikan child servernya lalu kembali ke prompt `zsh` di folder proyek. Mengetik di pane `STOPPED` atau klik **Shell** langsung membuka sesi `zsh`.
- **Batch & Startup Ordering**: Kontrol **Start All**, **Stop All**, dan **Restart All** dalam 1 klik dengan urutan daftar server dan `startupDelayMs` opsional.
- **Monitoring & Alerting**: Deteksi port TCP aktif (`:port` klik-buka browser), pemantauan CPU% & RAM MB per server, *Auto-restart on crash* + notifikasi macOS (`UNUserNotificationCenter`), badge error/port pada tab & sidebar tersembunyi, serta **Port Inspector** (`lsof` seluruh port listening macOS + Kill PID 2 langkah).
- **Terminal Tools & Quick Snippets**: Search log (`Cmd+F`), copy output, simpan log ke `.log`, live uptime, Quick Snippets global & per-server, serta **Menu Bar Tray** (`NSStatusBar`).
- **Persistensi Konfigurasi**: Tersimpan lokal di `~/Library/Application Support/WaalDeck/waaldeck-config.json` (mendukung Export/Import JSON).

## Tech Stack
- **Desktop & UI**: SwiftUI + AppKit (`WaalDeckApp`, `WorkspaceStore`, `TrayController`)
- **Terminal Engine**: `SwiftTerm` + POSIX `openpty` (`PtyManager`, `PtySession`, `ZshIntegration` `preexec`/`precmd` via `ZDOTDIR`)
- **Monitoring & System**: `lsof` (`PortMonitor`), `ps` (`ProcessTree`, `ResourceMonitor`), `UserNotifications`
- **Build & Packaging**: Swift Package Manager (`native/Package.swift`, macOS 14+, Swift 5.9 tools-version) + `native/scripts/package-mac.sh` (`.app` & `.dmg`)

## Struktur Proyek
```text
├── Makefile
├── README.md
├── build/
│   ├── icon.icns
│   └── icon.png
├── docs/
│   ├── NATIVE_SWIFT_MIGRATION_STRATEGY.md
│   └── TECHNICAL_STRATEGY.md
└── native/
    ├── Info.plist
    ├── Package.swift
    ├── Sources/
    │   ├── WaalDeckCore/      # PtyManager (+Lifecycle/+Streaming), PtyManagedSession, PtyStreamParser, ConfigStore, PortMonitor, ResourceMonitor
    │   ├── WaalDeck/          # SwiftUI + AppKit UI, TerminalPaneView (+HeaderView/+Bars), ServerBadges, Sheets, TrayController
    │   └── WaalDeckVerify/    # Integration verification runner (Wave N1–N5)
    └── scripts/
        ├── package-mac.sh     # Release build + WaalDeck.app + DMG + /Applications install
        └── benchmark-ram.sh   # 5-server RAM & startup measurement
```

## Perintah Build, Verifikasi & Packaging
```bash
make run        # jalankan WaalDeck langsung dari source (development)
make test-unit  # jalankan unit test cepat (WaalDeckVerify --unit, tanpa PTY)
make verify     # jalankan seluruh suite unit + integrasi WaalDeckVerify (Wave N1–N5)
make build      # build release binary SwiftPM
make package    # package menjadi native/dist/WaalDeck.app & .dmg
make install    # build, package .dmg, dan pasang ke /Applications/WaalDeck.app
make benchmark  # benchmark startup & konsumsi RAM (5-server workspace)
```

## Dokumentasi Strategi
- Migrasi Swift Native (Wave N1–N6 & Benchmark): [docs/NATIVE_SWIFT_MIGRATION_STRATEGY.md](./docs/NATIVE_SWIFT_MIGRATION_STRATEGY.md)
- Arsitektur Awal Versi Electron (Arsip Historis): [docs/TECHNICAL_STRATEGY.md](./docs/TECHNICAL_STRATEGY.md)

## Status Migrasi
- [x] **Wave N1**: Scaffolding SwiftPM, Window Native & Verifikasi `SwiftTerm` + POSIX PTY
- [x] **Wave N2**: Core `PtyManager` (Opsi A Persistent Shell, OSC Hooks, Ring Buffer & Cleanup)
- [x] **Wave N3**: `ConfigStore` Kompatibel, Multi-Server Grid (`2×2`, `Auto`, `Tabs`) & Batch Controls
- [x] **Wave N4**: Monitoring (`PortMonitor`, `ResourceMonitor`), Quick Snippets & Fitur Terminal Lanjutan
- [x] **Wave N5**: Debugging Tools (`PortInspectorSheet`, Alert Badges) & macOS Menu Bar Tray (`TrayController`)
- [x] **Wave N6**: Packaging `.app` / `.dmg`, Benchmark RAM, Cutover & Cleanup file Electron lama
