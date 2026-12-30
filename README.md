# WaalDeck (macOS Desktop)

Aplikasi desktop macOS native (**SwiftUI + AppKit + SwiftTerm**) untuk mengelola, menjalankan, memantau, dan menghentikan banyak server lokal dari satu jendela terpusat (~5,7 MB app bundle, ~62 MB physical memory footprint idle 5-pane).

## Cara Pasang
Butuh Mac dengan chip Apple (M1 atau lebih baru) dan macOS 14 (Sonoma) atau lebih baru.

1. Buka file `WaalDeck-0.1.0-arm64.dmg`, lalu seret **WaalDeck** ke folder **Applications**.
2. Buka WaalDeck dari Applications. Saat pertama kali dibuka, macOS akan menampilkan peringatan karena aplikasi ini belum terdaftar di Apple. Tutup peringatannya, jangan pilih **Move to Trash**.
3. Buka **System Settings → Privacy & Security**, gulir ke bawah, klik **Open Anyway** di samping nama WaalDeck, lalu konfirmasi. Ini cukup dilakukan sekali untuk setiap versi yang dipasang.
4. Di WaalDeck, klik **Tambah**, isi nama, folder proyek, dan perintah untuk menjalankan server (misalnya `npm run dev`), lalu klik tombol ▶.

Untuk memperbarui, tutup WaalDeck dulu karena server yang sedang berjalan akan ikut berhenti, lalu ulangi langkah di atas dan pilih **Replace**. Daftar server Anda tetap tersimpan.

## Fitur Utama
- **Multi-Server Grid & Header Responsif**: Tampilan **Grid 2×2**, **Auto Grid** adaptif (`minimum: 460 pt`), dan **Tabs / Focus Mode** (`SwiftTerm.TerminalView` tetap persisten saat berpindah layout/tab). Klik card server di sidebar untuk memfokuskan satu terminal: tombol **Tabs** ikut menyala, sedangkan layout tersimpan (mis. **Auto**) tidak berubah dan kembali aktif saat fokus ditutup. Header kartu terminal otomatis beradaptasi (`ViewThatFits` + menu overflow `...`) dan seluruh pill status/metrik terkunci satu baris agar tidak terlipat vertikal.
- **Persistent Interactive Shell (`zsh`) & Zero-RAM Standby Prompt**: Saat dibuka, pane `STOPPED` langsung menampilkan prompt direktori virtual (`~/.../folder % `) tanpa men-spawn proses `zsh` (**0 MB RAM** tambahan). Begitu Anda mulai mengetik, klik **Shell**, atau klik **Start**, prompt virtual otomatis dibersihkan dan sesi `/bin/zsh -l` asli macOS via POSIX `openpty` berjalan. Menekan `Ctrl+C` atau **Stop** menghentikan child server lalu kembali ke prompt `zsh`.
- **Batch, Drag-and-Drop Order & Startup Delay**: Kontrol **Start All**, **Stop All**, **Restart All**, dan **Clear All** (`⇧⌘K` atau dari Menu Bar Tray) dalam 1 klik, urutan eksekusi yang bisa diatur lewat **drag-and-drop card** (maupun tombol `↑`/`↓`) di sidebar **WORKSPACE SERVERS** tanpa mematikan terminal aktif (daftar ikut bergulir saat card digeser jauh, dan tab yang tampil tidak berganti), serta `startupDelayMs` opsional.
- **Aksen Warna Card Unik Otomatis**: Pembuatan terminal baru otomatis menghasilkan warna hex `#RRGGBB` acak yang belum dipakai terminal lain (termasuk deteksi bentrok dengan preset lama); saat edit tersedia tombol **Acak Warna Unik** dan penguncian preset yang sudah terpakai.
- **Monitoring & Alerting**: Deteksi port TCP aktif (`:port` klik-buka browser), pemantauan CPU% & RAM MB per server, *Auto-restart on crash* + notifikasi macOS (`UNUserNotificationCenter`), badge error/port pada tab & sidebar tersembunyi, serta **Port Inspector** (`lsof` seluruh port listening macOS + Kill PID 2 langkah).
- **Terminal Tools & Quick Snippets**: Search log (tombol kaca pembesar di header terminal), copy output, simpan log ke `.log`, live uptime, Quick Snippets global & per-terminal (tombol **Atur** di baris snippet terminal membuka pilihan **Terminal ini** / **Global**), serta **Menu Bar Tray** (`NSStatusBar`).
- **Persistensi Konfigurasi**: Tersimpan lokal di `~/Library/Application Support/WaalDeck/waaldeck-config.json` (mendukung Export/Import JSON).

## Tech Stack
- **Desktop & UI**: SwiftUI + AppKit (`WaalDeckApp`, `WorkspaceStore`, `TrayController`)
- **Terminal Engine**: `SwiftTerm` + POSIX `openpty` (`PtyManager`, `PtySession`, `ZshIntegration` `preexec`/`precmd` via `ZDOTDIR`)
- **Monitoring & System**: `lsof` (`PortMonitor`), `ps` (`ProcessTree`, `ResourceMonitor`), `UserNotifications`
- **Build & Packaging**: Swift Package Manager (`native/Package.swift`, macOS 14+, Swift 5.9 tools-version) + `native/scripts/package-mac.sh` (`.app` & `.dmg`)

## Struktur Proyek
```text
├── .agents/
│   ├── hooks.json             # Boundary guard PreToolUse (edit_file/write_file)
│   ├── hooks/guard-workspace.py
│   ├── rules/                 # waaldeck-core.md, waaldeck-ui.md
│   └── skills/                # waaldeck-feature-cycle, waaldeck-release-verify
├── AGENTS.md                  # Instruksi workspace & Definition of Done
├── Makefile
├── README.md
├── build/
│   ├── icon.icns              # Ikon aplikasi (huruf W + kursor terminal)
│   └── icon.png               # Sumber ikon 1024×1024
├── docs/
│   ├── NATIVE_SWIFT_MIGRATION_STRATEGY.md
│   └── TECHNICAL_STRATEGY.md
└── native/
    ├── Info.plist
    ├── Package.swift
    ├── Sources/
    │   ├── WaalDeckCore/      # PtyManager (+Lifecycle/+Streaming), PtyManagedSession, PtyStreamParser, ConfigStore, ServerColorGenerator, PortMonitor, ResourceMonitor
    │   ├── WaalDeck/          # SwiftUI + AppKit UI, TerminalPaneView (+HeaderView/+Bars), SidebarView, SidebarDragSupport, ServerBadges, ServerColors, Sheets, TrayController
    │   └── WaalDeckVerify/    # Fast unit (--unit) & integration verification runner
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
- [x] **Post-Cutover UX & Agentic Polish**:
  - Setup `AGENTS.md`, `.agents/rules/`, `.agents/skills/`, `.agents/hooks.json`, dan mode cepat `make test-unit`
  - Layout responsif (`ViewThatFits` header, `fixedSize` badge, adaptive `Auto Grid`)
  - Aksen warna card acak & unik `#RRGGBB` otomatis saat tambah server (`ServerColorGenerator`)
  - Virtual standby prompt (`0 MB RAM` sampai diketik/dinyalakan)
  - Batch **Clear All** output (`⇧⌘K` + Menu Bar Tray)
  - Drag-and-drop reorder card di sidebar **WORKSPACE SERVERS** (`SidebarDragSupport` dengan `DragGesture` + garis indikator drop), akurat untuk daftar panjang yang di-scroll dan tetap mulus saat satu terminal difokuskan
  - Tombol layout **Tabs** menyala saat satu terminal difokuskan
  - Ikon aplikasi baru: huruf **W** + kursor terminal
