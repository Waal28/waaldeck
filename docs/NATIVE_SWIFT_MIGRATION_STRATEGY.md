# Strategi Migrasi ke Native macOS (Swift + SwiftUI/AppKit + SwiftTerm) — WaalDeck

Dokumen ini berisi analisis teknis, pemetaan arsitektur dari versi Electron (Wave 1–7), mitigasi kendala lingkungan lokal, serta roadmap eksekusi bertahap (*wave-by-wave*) untuk membangun ulang **WaalDeck** menjadi aplikasi macOS native yang jauh lebih hemat memori.

---

## 1. Hasil Analisis Lingkungan Pengembangan Saat Ini

Hasil inspeksi toolchain pada mesin target:
- **OS**: macOS `14.6.1` (Sonoma, Apple Silicon `arm64`)
- **Swift Compiler**: `Apple Swift 6.0.3` (`swiftlang-6.0.3.1.10`, target `arm64-apple-macosx14.0`)
- **Developer Tools**: `/Library/Developer/CommandLineTools` aktif; **Xcode penuh (`xcodebuild`) tidak terpasang**.

### Implikasi Penting Terhadap Strategi Build
1. **Tidak perlu install Xcode penuh** untuk mengembangkan maupun memaketkan aplikasi:
   - Kompilasi menggunakan **Swift Package Manager (`swift build`)** dengan SDK macOS dari Command Line Tools (`SwiftUI`, `AppKit`, `Foundation`, `Darwin`, `UserNotifications`).
   - Packaging `.app` dan `.dmg` dilakukan lewat skrip shell (`native/scripts/package-mac.sh`) yang menyusun struktur `WaalDeck.app/Contents/{MacOS,Resources}` (`Info.plist`, `PkgInfo`, `icon.icns`), `codesign --sign -`, dan `hdiutil create`.
2. **Swift 6 Concurrency Mode**:
   - Swift 6 mengaktifkan *strict concurrency checking* secara default. Untuk mempercepat migrasi dan menghindari friksi dengan library eksternal (`SwiftTerm`), `Package.swift` disarankan memakai `swiftLanguageMode(.v5)` (atau `@MainActor` yang eksplisit pada UI store & `NSViewRepresentable`).

---

## 2. Mengapa Migrasi ke Swift Native & Target Efisiensi Memori

| Aspek | Versi Saat Ini (Electron) | Target Native (Swift + SwiftTerm) |
| :--- | :--- | :--- |
| **UI & Rendering** | Chromium + React + `@xterm/xterm` (DOM/Canvas) | **SwiftUI** + **AppKit** (`SwiftTerm` CoreText/CoreGraphics) |
| **Runtime Tambahan** | Chromium + Node.js (`node-pty` native addon) | **Tidak ada** (binary Mach-O native macOS) |
| **Overhead RAM App (di luar server user)** | ~150–300 MB *(Multi-process Renderer + Main)* | **~25–60 MB** *(1 proses native, tanpa WebView)* |
| **Ukuran Installer `.dmg`** | ~107 MB | **~5–15 MB** |
| **Waktu Startup** | ~1–2 detik | **< 0.3 detik** |

---

## 3. Strategi Coexistence & Kompatibilitas Data

Agar workflow harianmu tidak terganggu selama proses migrasi:

1. **Isolasi di Subfolder `native/`**:
   - Kode Electron (`electron/`, `src/`, `shared/`, `dist/`) tetap utuh dan bisa dipakai kapan saja hingga versi Swift Native mencapai paritas fitur penuh.
   - Seluruh proyek Swift ditempatkan di `native/` (`native/Package.swift`, `native/Sources/WaalDeck/...`).
2. **Kompatibilitas 100% `waaldeck-config.json`**:
   - Model `Codable` di Swift memakai skema JSON yang identik dengan `WorkspaceConfig`, `ServerConfig`, dan `QuickSnippet` di [shared/types.ts](../shared/types.ts).
   - Saat pertama kali dijalankan, `ConfigStore.swift` membaca konfigurasi Electron yang sudah ada di `~/Library/Application Support/waaldeck/waaldeck-config.json` (fallback ke `WaalDeck`), sehingga seluruh daftar server, env, delay, dan snippets yang sudah kamu atur langsung terbawa tanpa setup ulang.

---

## 4. Pemetaan Arsitektur & Fitur (Electron → Swift Native)

| Modul Electron Saat Ini | Padanan Native Swift | Catatan Teknis |
| :--- | :--- | :--- |
| `electron/main/index.ts` | `WaalDeckApp.swift` + `AppDelegate` | Lifecycle app, window utama, `applicationShouldTerminate` cleanup |
| `electron/main/ptyManager.ts` | `PtyManager.swift` (`+Lifecycle`, `+Streaming`) + `PtyManagedSession.swift` + `PtyStreamParser.swift` + `PtySession.swift` | POSIX `openpty` + `DispatchSourceRead` + parser UTF-8/OSC |
| `electron/main/zshIntegration.ts` | `ZshIntegration.swift` | Tetap memakai wrapper `ZDOTDIR` + OSC `\e]777;waaldeck;...\a` |
| `electron/main/shellEnv.ts` | `ShellEnv.swift` | Probe `/bin/zsh -ilc` sekali saat startup + cache `PATH` |
| `electron/main/configStore.ts` | `ConfigStore.swift` | `Codable` + atomic write (`Data.write(..., options: .atomic)`) |
| `electron/main/processTree.ts` | `ProcessTree.swift` | Shared `ps -eo pid=,ppid=,%cpu=,rss=` & subtree traversal |
| `electron/main/portMonitor.ts` | `PortMonitor.swift` | `lsof` per PID tree + Port Inspector + `killProcessByPid` |
| `electron/main/resourceMonitor.ts` | `ResourceMonitor.swift` | Agregasi CPU% & RSS MB per server tiap 3 detik |
| `electron/main/tray.ts` | `TrayController.swift` | `NSStatusBar.system.statusItem` (Menu Bar icon + status + Start/Stop All) |
| `Notification` (Electron) | `NotificationManager.swift` | `UNUserNotificationCenter` (saat dibundle `.app`) + fallback aman |
| `src/components/TerminalPane.tsx` | `TerminalPaneView.swift` + `TerminalPaneHeaderView.swift` + `TerminalPaneBars.swift` + `ServerBadges.swift` | Membungkus `SwiftTerm.TerminalView` + header kontrol + Snippets + Search |
| `src/components/TerminalGrid.tsx` | `TerminalGridView.swift` | Mode `Grid 2×2`, `Auto Grid`, dan `Tabs / Focus` (NSView tetap hidup di memori) |
| `src/components/Sidebar.tsx` | `SidebarView.swift` | Urutan startup, reorder, status/alert badges, port/RAM, Export/Import JSON |
| `src/components/TopBar.tsx` | Toolbar / Header SwiftUI | Running/Shell counter, Start/Stop/Restart All, Layout switcher, Ports, Snippets |
| `ServerModal`, `GlobalSnippetsModal`, `PortInspectorModal` | Sheet SwiftUI (`ServerEditorSheet`, `SnippetsSheet`, `PortInspectorSheet`) | Native `NSOpenPanel` (`cwd`), `NSSavePanel` (Save `.log` & Export `.json`) |

---

## 5. Risiko Teknis Khusus Swift Native & Mitigasi

1. **Sinkronisasi `SwiftTerm` dengan Persistent Interactive Shell (Opsi A)**
   - **Risiko**: `SwiftTerm.LocalProcessTerminalView` membungkus PTY secara internal sehingga sulit menyaring marker OSC internal `\e]777;waaldeck;...\a` sebelum dirender, serta sulit melakukan *kill child processes only* (mematikan server tanpa mematikan shell `zsh`).
   - **Mitigasi**: Gunakan **`SwiftTerm.TerminalView`** (bukan `LocalProcessTerminalView`) yang dihubungkan ke **`PtySession.swift`** milik kita sendiri memakai POSIX `openpty`/`fork`/`execv` (atau `posix_spawn` dengan `setsid` + `TIOCSCTTY`). Dengan kontrol penuh atas file descriptor master PTY:
     - Kita bisa menyaring marker OSC `preexec`/`precmd` di `PtySession` persis seperti di versi Electron.
     - Kita bisa mempertahankan `ringBuffer` (untuk Save `.log` & Copy) dan melakukan `SIGTERM`/`SIGKILL` hanya pada descendant PIDs saat **Stop** (`running` → `shell`).

2. **Fokus Keyboard & Scrollback pada `NSViewRepresentable` di SwiftUI**
   - **Risiko**: Ketika berpindah tab di mode `Tabs` atau mengganti layout `2×2` ↔ `Focus`, `SwiftUI` dapat menghancurkan dan membuat ulang `NSView`, menyebabkan output terminal reset atau fokus keyboard hilang.
   - **Mitigasi**: Simpan instance `SwiftTerm.TerminalView` di dalam `PtySession` / cache coordinator (`TerminalViewRegistry`) per `serverId`, sehingga pergantian layout maupun tab hanya memindahkan/menyembunyikan `NSView` yang sama tanpa mereset buffer atau kehilangan kursor.

3. **Distribusi `.app` Tanpa Xcode (`swift build`)**
   - **Risiko**: `swift build` hanya menghasilkan executable CLI Mach-O, bukan `.app` bundle, sehingga `UNUserNotificationCenter`, ikon Dock, dan perilaku Finder/Applications tidak aktif jika dijalankan langsung sebagai binary mentah.
   - **Mitigasi**: Buat skrip `native/scripts/package-mac.sh` untuk membungkus binary release menjadi `WaalDeck.app` lengkap dengan `Info.plist`, `icon.icns` (pakai ulang `build/icon.icns`), ad-hoc `codesign`, dan `hdiutil` `.dmg`.

---

## 6. Roadmap Migrasi Per Wave

### Wave N1 — Scaffolding SwiftPM, Window Native & Verifikasi `SwiftTerm` + POSIX PTY
- **Target**: Proyek SwiftPM berdiri di `native/`, berhasil mengunduh & mengompilasi `SwiftTerm`, membuka jendela native macOS, dan menjalankan 1 shell `/bin/zsh -l` interaktif lewat POSIX `openpty`.
- **Lingkup Pekerjaan**:
  - Setup `native/Package.swift` (`macOS(.v14)`, dependency `SwiftTerm`).
  - Implementasi `ShellEnv.swift` dan prototipe `PtySession.swift` (spawn `/bin/zsh -l`, read loop `DispatchSourceRead`, write, resize `ioctl TIOCSWINSZ`, clean close).
  - Buat `TerminalCanvasView.swift` (`NSViewRepresentable` membungkus `SwiftTerm.TerminalView`) dan window awal di `WaalDeckApp.swift`.
- **Kriteria Selesai (DoD)**:
  - `swift build` lulus tanpa error.
  - Aplikasi native terbuka, shell `/bin/zsh` tampil berwarna normal di `SwiftTerm`, menerima input keyboard, `Ctrl+C`, dan auto-resize.

### Wave N2 — Core `PtyManager` (Opsi A Persistent Shell, OSC Hooks, Ring Buffer & Cleanup)
- **Target**: Siklus hidup terminal lengkap sesuai Opsi A + keamanan shutdown bersih tanpa zombie process.
- **Lingkup Pekerjaan**:
  - Implementasi `ZshIntegration.swift` (`ZDOTDIR` wrapper + `preexec`/`precmd` OSC markers).
  - Implementasi `PtyManager.swift`: parser OSC (tahan chunk terpotong), state `stopped`/`starting`/`shell`/`running`/`stopping`/`error`, `openShell`, `startServer`, `stopServer` (kill descendants → kembali ke `shell`), `closeShell`, `restartServer`, output batching (`~16ms`), dan `ringBuffer`.
  - Graceful cleanup semua PTY di `applicationWillTerminate`.
- **Kriteria Selesai (DoD)**:
  - `Start` → `Ctrl+C` / `Stop` turun kembali ke prompt `zsh` (`shell`) dan bisa langsung diketik manual.
  - `Stop` langsung membebaskan port child process; quit app menutup seluruh PTY tanpa sisa proses.

### Wave N3 — ConfigStore Kompatibel, Multi-Server Grid (`2×2`, `Auto`, `Tabs`) & Batch Controls
- **Target**: Seluruh fungsi utama WaalDeck berjalan di UI native dan langsung membaca config `waaldeck-config.json` yang sudah ada.
- **Lingkup Pekerjaan**:
  - Implementasi `Models.swift` (`Codable`) dan `ConfigStore.swift` (baca/tulis `waaldeck-config.json` kompatibel Electron, atomic write, merge/export/import).
  - Implementasi `TerminalViewRegistry` agar `SwiftTerm.TerminalView` tetap persisten saat pindah tab/focus.
  - UI SwiftUI: `TopBarView`, `SidebarView` (urutan startup, reorder naik/turun, CRUD, Export/Import), `TerminalGridView` (`2×2`, `Auto`, `Tabs`), `TerminalPaneView`, dan `ServerEditorSheet` (dengan `NSOpenPanel`).
  - Batch execution `Start All` (dengan `startupDelayMs` + pembatalan aman), `Stop All`, dan `Restart All`.
- **Kriteria Selesai (DoD)**:
  - Konfigurasi 5 server yang sudah ada langsung termuat otomatis.
  - 1 klik **Start All** menyalakan semua server di Grid `2×2` / `Tabs`; 1 klik **Stop All** mematikan seluruhnya.

### Wave N4 — Monitoring (`PortMonitor`, `ResourceMonitor`), Quick Snippets & Fitur Terminal Lanjutan
- **Target**: Paritas penuh fitur produktivitas & monitoring dari Wave 4 dan Wave 6 Electron.
- **Lingkup Pekerjaan**:
  - Implementasi `ProcessTree.swift`, `PortMonitor.swift`, dan `ResourceMonitor.swift` (deteksi `:port` klik-buka `NSWorkspace`, CPU% & RAM MB per server).
  - Implementasi *Auto-restart on crash* (proteksi crash-loop 5×/60 detik, abaikan `Ctrl+C`) + notifikasi macOS.
  - Fitur terminal di `TerminalPaneView`: Search log (`Cmd+F` via API `SwiftTerm`), Copy output, Save Log ke `.log` (`NSSavePanel`), live Uptime.
  - Quick Snippets bar di setiap pane + `SnippetsSheet` (global & per-server).
- **Kriteria Selesai (DoD)**:
  - Port aktif, CPU%, dan RAM MB tampil real-time di pane & Sidebar.
  - Quick Snippets berjalan 1 klik; Search & Save Log berfungsi penuh.

### Wave N5 — Debugging Tools (`PortInspector`, Alert Badges) & macOS Menu Bar Tray
- **Target**: Paritas penuh fitur Wave 7 dan Menu Bar Tray.
- **Lingkup Pekerjaan**:
  - Implementasi `PortInspectorSheet.swift` (`lsof` seluruh port listening macOS + `Kill PID` dengan konfirmasi 2 langkah).
  - Tab & Sidebar Alert Badges (deteksi crash, error pattern `EADDRINUSE`/`FATAL`/`SyntaxError`, dan port baru saat tab tersembunyi).
  - Implementasi `TrayController.swift` (`NSStatusBar` icon + counter `running/total` + kontrol Start/Stop per server & batch).
- **Kriteria Selesai (DoD)**:
  - Kontrol dasar tersedia dari Menu Bar macOS, alert tab muncul & hilang otomatis saat dibuka, dan Port Inspector dapat membebaskan port luar.

### Wave N6 — Packaging `.app` / `.dmg`, Benchmark RAM & Cutover
- **Target**: Aplikasi native siap dipakai harian di `/Applications` dan terukur lebih hemat memori daripada versi Electron.
- **Lingkup Pekerjaan**:
  - Buat `native/scripts/package-mac.sh` (build release SwiftPM → `WaalDeck.app` + `Info.plist` + `icon.icns` + `codesign` + `.dmg`).
  - Uji jalankan `WaalDeck.app` langsung dari Finder/Applications (verifikasi `PATH` `nvm`/`brew`, notifikasi native, dan `lsof`/`ps`).
  - Benchmark di **Activity Monitor**: bandingkan konsumsi RAM & waktu startup versi Electron vs versi Swift Native pada skenario 5 server aktif yang sama.
- **Kriteria Selesai (DoD)**:
  - `WaalDeck.app` native berjalan mandiri tanpa terminal bantuan dan terbukti jauh lebih ringan di RAM, siap menggantikan build Electron.

---

## 7. Status Eksekusi Migrasi Native
- [x] **Wave N1**: Scaffolding SwiftPM, Window Native & Verifikasi `SwiftTerm` + POSIX PTY
- [x] **Wave N2**: Core `PtyManager` (Opsi A Persistent Shell, OSC Hooks, Ring Buffer & Cleanup)
- [x] **Wave N3**: ConfigStore Kompatibel, Multi-Server Grid (`2×2`, `Auto`, `Tabs`) & Batch Controls
- [x] **Wave N4**: Monitoring (`PortMonitor`, `ResourceMonitor`), Quick Snippets & Fitur Terminal Lanjutan
- [x] **Wave N5**: Debugging Tools (`PortInspector`, Alert Badges) & macOS Menu Bar Tray
- [x] **Wave N6**: Packaging `.app` / `.dmg`, Benchmark RAM & Cutover

### Hasil Benchmark & Cutover (Wave N6)
Diukur dengan [`native/scripts/benchmark-ram.sh`](../native/scripts/benchmark-ram.sh) pada konfigurasi 5-server yang sama (`grid2x2`, 5 pane terpasang di workspace):

| Metrik | Electron (`dist/mac-arm64/WaalDeck.app`) | Swift Native (`/Applications/WaalDeck.app`) | Selisih |
| --- | --- | --- | --- |
| Ukuran `.app` | `290M` | `5.7M` | **51× lebih kecil** |
| Ukuran `.dmg` | `107M` (`dist/WaalDeck-0.1.0-arm64.dmg`) | `2.2M` (`native/dist/WaalDeck-0.1.0-arm64.dmg`) | **48× lebih kecil** |
| Jumlah proses host | `4` (`Main`, `GPU`, `Utility`, `Renderer`) | `1` (`WaalDeck`) | **4× lebih sedikit** |
| Startup ke proses siap | `247 ms` | `211 ms` | Lebih cepat |
| Host RSS (`ps`) | `377.6 MB` | `119.6 MB` | **-68.3%** |
| Physical Footprint (`footprint`) | `254.0 MB` | `62.0 MB` | **-75.6% (4.1× lebih hemat RAM)** |

- **Artefak Distribusi**: `/Applications/WaalDeck.app` (signed ad-hoc via `codesign --force --deep --sign -`), `native/dist/WaalDeck.app`, dan `native/dist/WaalDeck-0.1.0-arm64.dmg` (terverifikasi `hdiutil verify`).
- **Script Cutover (`Makefile`) & Cleanup**: `make build`, `make run`, `make test-unit`, `make verify`, `make package`, `make install`, dan `make benchmark`. Setelah Wave N6 terverifikasi, seluruh kode/artefak Electron lama (`electron/`, `src/`, `shared/`, `node_modules/`, `out/`, `dist/`, dan config Vite/Electron) telah dibersihkan dari workspace.
- **Penyempurnaan Pasca-Cutover**: Header pane responsif (`ViewThatFits`), warna aksen card acak & unik `#RRGGBB` (`ServerColorGenerator`), virtual standby prompt (`0 MB RAM` saat idle), **Clear All** output (`⇧⌘K` + Tray), serta drag-and-drop reorder card di sidebar (`SidebarDragSupport`), dan ikon aplikasi baru (huruf W + kursor terminal).
