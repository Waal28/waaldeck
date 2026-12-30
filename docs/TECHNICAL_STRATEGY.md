# Strategi Penerapan Teknis — WaalDeck (macOS Desktop)

> **Arsip historis.** Dokumen ini membahas versi Electron yang sudah dihapus dan tidak berlaku untuk kode sekarang. Untuk arsitektur saat ini, lihat [AGENTS.md](../AGENTS.md) dan [README.md](../README.md).

Dokumen ini menjadi acuan arsitektur, kontrak teknis, risiko macOS, dan tahapan pengerjaan (*wave-by-wave*) sebelum implementasi kode dimulai.

---

## 1. Latar Belakang & Tujuan

### Masalah
Menjalankan 4 server pengembangan lokal secara bersamaan memaksa developer membuka 4 jendela/tab terminal terpisah, berpindah direktori (`cd`), mengetik command berulang, memantau log yang terpecah, dan mematikan proses satu per satu (sering meninggalkan *zombie process* atau port nyangkut).

### Tujuan Utama
Membangun **aplikasi desktop macOS mandiri** (berjalan di Dock sebagai `.app`) yang memungkinkan pengguna:
1. Menyimpan konfigurasi daftar server beserta *working directory* (`cwd`), command, environment variable, dan grup/profil proyek.
2. Menyalakan (**Start All**), mematikan (**Stop All**), atau memulai ulang (**Restart All**) seluruh server dengan **1 klik**.
3. Memantau output real-time dari **4 terminal sekaligus dalam tampilan Grid 2x2** (atau fokus 1 terminal).
4. Berinteraksi langsung dengan proses yang berjalan (warna ANSI, input keyboard, `Ctrl+C`, reload command seperti `rs`).
5. Memastikan seluruh child process bersih saat dihentikan atau saat aplikasi ditutup.

---

## 2. Tech Stack Terpilih (Opsi 1)

| Lapisan | Teknologi | Peran |
| :--- | :--- | :--- |
| **Desktop Runtime** | **Electron** | Wrapper desktop macOS, manajemen window, Tray/Menu Bar, lifecycle app (`before-quit`) |
| **Bahasa Utama** | **TypeScript** | Type-safety antara Main Process, Preload, dan Renderer |
| **Build Tooling** | **`electron-vite`** + **Vite** | Bundling terpisah untuk `main`, `preload`, dan `renderer` dengan HMR cepat |
| **PTY Engine** | **`node-pty`** | Menjalankan pseudo-terminal macOS (`zsh`) asli sehingga mendukung warna ANSI, ukuran kolom/baris, dan input interaktif |
| **Frontend UI** | **React** + **Tailwind CSS** + **`lucide-react`** | Antarmuka Grid 2x2, sidebar server, modal konfigurasi, status indicator |
| **Terminal Renderer** | **`@xterm/xterm`** + addons (`fit`, `search`, `web-links`) | Komponen terminal emulator standar industri di sisi UI |
| **Config Persistence** | **JSON file** di `app.getPath('userData')` | Penyimpanan profil & daftar server tanpa butuh database eksternal |
| **Packaging** | **`electron-builder`** | Build menjadi `.app` / `.dmg` macOS (`arm64` / universal) |

### Catatan Lingkungan Pengembangan Saat Ini
- OS: macOS
- Node.js terdeteksi: `v24.22.3` (`npm` `11.19.1`)
- Xcode Command Line Tools: `/Library/Developer/CommandLineTools` (dibutuhkan `node-gyp` saat kompilasi `node-pty`)

---

## 3. Arsitektur Sistem

### 3.1 Diagram Alur Data (IPC & PTY)

```mermaid
flowchart LR
    subgraph Renderer["Renderer Process (React + xterm.js)"]
        UI["Grid 2x2 / Tab UI"]
        XTerm["xterm.js Instances"]
        Controls["Start All / Stop All / Config Form"]
    end

    subgraph Preload["Preload Script (contextBridge)"]
        API["window.terminalAPI (Typed IPC)"]
    end

    subgraph Main["Electron Main Process (Node.js)"]
        IPC["IPC Handlers"]
        PtyMgr["PtyManager (node-pty)"]
        Cfg["ConfigStore (JSON)"]
        Port["Port & Health Monitor"]
    end

    subgraph OS["macOS Processes"]
        S1["Server 1 (zsh + process group)"]
        S2["Server 2 (zsh + process group)"]
        S3["Server 3 (zsh + process group)"]
        S4["Server 4 (zsh + process group)"]
    end

    Controls -->|action| API
    XTerm <-->|input / output stream| API
    API <-->|ipcRenderer / ipcMain| IPC
    IPC --> PtyMgr
    IPC --> Cfg
    IPC --> Port
    PtyMgr <--> S1
    PtyMgr <--> S2
    PtyMgr <--> S3
    PtyMgr <--> S4
```

### 3.2 Prinsip Keamanan Electron
- `nodeIntegration: false` dan `contextIsolation: true` wajib aktif di seluruh `BrowserWindow`.
- Renderer tidak boleh mengakses `fs`, `child_process`, atau `node-pty` secara langsung.
- Seluruh komunikasi melewati `electron/preload/index.ts` melalui API whitelist (`contextBridge.exposeInMainWorld`).

---

## 4. Rencana Struktur Direktori Proyek

```text
terminal-manager/
├── build/
│   ├── icon.png                    # Ikon sumber 1024x1024
│   ├── icon.icns                   # Ikon aplikasi macOS
│   └── afterPack.cjs               # Hook executable permission node-pty
├── docs/
│   └── TECHNICAL_STRATEGY.md       # Dokumen strategi & roadmap wave
├── electron/
│   ├── main/
│   │   ├── index.ts                # Entry point Electron, BrowserWindow, app lifecycle
│   │   ├── ipcHandlers.ts          # Registrasi ipcMain handlers
│   │   ├── ptyManager.ts           # Manajemen persistent PTY shell, OSC hooks & cleanup
│   │   ├── zshIntegration.ts       # Wrapper ZDOTDIR (preexec/precmd OSC markers)
│   │   ├── shellEnv.ts             # Resolver PATH & env login shell macOS (zsh)
│   │   ├── configStore.ts          # Baca/tulis JSON workspace & server configs
│   │   ├── portMonitor.ts          # Deteksi port aktif per server PID tree & Port Inspector
│   │   ├── resourceMonitor.ts      # Monitoring CPU % & RAM (RSS MB) per server PID tree
│   │   ├── processTree.ts          # Helper shared ps snapshot & subtree PID traversal
│   │   └── tray.ts                 # Integrasi Menu Bar macOS
│   └── preload/
│       └── index.ts                # contextBridge API yang aman & ter-type
├── shared/
│   ├── types.ts                    # Shared interfaces (ServerConfig, ServerRuntimeInfo, WorkspaceConfig)
│   └── ipcChannels.ts              # Konstanta nama channel IPC
├── src/                            # Frontend React + Vite
│   ├── main.tsx
│   ├── App.tsx
│   ├── env.d.ts
│   ├── components/
│   │   ├── Sidebar.tsx             # Daftar server workspace + kontrol individual & urutan startup
│   │   ├── TopBar.tsx              # Start All, Stop All, Restart All, switcher layout
│   │   ├── TerminalGrid.tsx        # Layout Grid 2x2 / Auto Grid / Tabs & Focus mode
│   │   ├── TerminalPane.tsx        # Wrapper @xterm/xterm + Search/Copy/Ports/Uptime/Shell controls
│   │   ├── ServerModal.tsx         # Form tambah/edit server + crash auto-restart & snippets
│   │   ├── GlobalSnippetsModal.tsx # Kelola quick snippets global workspace
│   │   └── PortInspectorModal.tsx  # Daftar port listening macOS & aksi Kill Port bentrok
│   ├── hooks/
│   │   └── useTerminalEvents.ts    # Listener event IPC (pty:data, server:status)
│   ├── utils/
│   │   └── serverColors.ts         # Palet warna aksen kartu/badge server
│   └── styles/
│       └── index.css
├── package.json
├── electron.vite.config.ts
├── tsconfig.json
├── tailwind.config.ts
├── postcss.config.cjs
└── electron-builder.yml
```

---

## 5. Model Data & Kontrak IPC

### 5.1 Struktur Data Inti (`shared/types.ts`)

```ts
export type ServerState =
  | 'stopped'
  | 'starting'
  | 'running'
  | 'shell'
  | 'stopping'
  | 'error';

export type WorkspaceLayout = 'grid-2x2' | 'grid-auto' | 'tabs';

export interface QuickSnippet {
  id: string;
  label: string;
  command: string;
  sendEnter?: boolean;        // default true: eksekusi langsung; false: tulis ke prompt tanpa Enter
}

export interface ServerConfig {
  id: string;
  name: string;
  cwd: string;
  command: string;
  shell?: string;             // default: /bin/zsh
  env?: Record<string, string>;
  autoStart?: boolean;
  autoRestartOnCrash?: boolean;
  notifyOnCrash?: boolean;
  startupDelayMs?: number;    // jeda sebelum server berikutnya saat Start All
  color?: string;             // aksen warna card/badge
  snippets?: QuickSnippet[];  // quick commands khusus server ini
}

export interface WorkspaceConfig {
  layout: WorkspaceLayout;
  servers: ServerConfig[];
  snippets?: QuickSnippet[];  // quick commands global untuk semua terminal
}

export interface ServerRuntimeInfo {
  serverId: string;
  state: ServerState;
  pid?: number;
  ports: number[];
  cpuPercent?: number;
  memoryMb?: number;
  exitCode?: number | null;
  signal?: number;
  startedAt?: number;
  restartCount?: number;
  errorMessage?: string;
}
```

### 5.2 Channel IPC Utama
- **Renderer → Main (Invoke / Request-Response)**:
  - `config:load` / `config:save` / `config:export` / `config:import`
  - `dialog:pickDirectory` (buka native macOS folder picker `dialog.showOpenDialog`)
  - `server:start` / `server:stop` / `server:restart`
  - `server:openShell` / `server:closeShell` (buka shell `zsh` interaktif / tutup PTY sepenuhnya)
  - `server:startAll` / `server:stopAll` / `server:restartAll`
  - `server:getStatus` / `server:getAllStatuses`
  - `ports:listSystem` / `ports:killPid` (daftar seluruh port TCP listening macOS & bebaskan port bentrok)
  - `pty:getBuffer` / `pty:clearBuffer` / `pty:saveLog` (ambil, bersihkan, atau ekspor ring buffer ke `.log`)
  - `shell:openExternal` (buka `http://localhost:<port>` atau link log di browser)
  - `app:getInfo`
- **Renderer → Main (One-way Send)**:
  - `pty:write` (`serverId`, `data`) — kirim ketikan user ke PTY
  - `pty:resize` (`serverId`, `cols`, `rows`) — sinkronisasi ukuran terminal
- **Main → Renderer (Events)**:
  - `pty:data` (`serverId`, `chunk`) — stream output terminal
  - `server:status` (`ServerRuntimeInfo`) — perubahan status, PID, port, atau exit code

---

## 6. Risiko Teknis Khusus macOS & Strategi Mitigasi

Bagian ini krusial agar aplikasi tidak hanya jalan di mode dev, tetapi juga andal saat dipakai sehari-hari:

1. **Masalah `PATH` Saat App Dibuka dari Finder/Dock**
   - **Risiko**: Di macOS, aplikasi GUI yang dibuka dari Finder tidak memuat `~/.zshrc`, sehingga `PATH` hanya berisi jalur sistem (`/usr/bin:/bin:...`) dan gagal menemukan `node`, `npm`, `brew`, `pyenv`, `go`, atau `php`.
   - **Mitigasi**:
     - Saat Main Process startup, jalankan probe shell login sekali (`/bin/zsh -ilc 'env -0'`) untuk mengambil environment & `PATH` user (dengan timeout aman).
     - Untuk session terminal, jalankan **persistent interactive login shell** (`/bin/zsh -l`) dengan wrapper `ZDOTDIR` (`zshIntegration.ts`) yang tetap memuat `~/.zshrc` asli user sekaligus mendaftarkan hook `preexec`/`precmd` via OSC internal (`\e]777;waaldeck;...`).
     - Saat `Ctrl+C` atau **Stop** dijalankan, hanya child process server yang dihentikan sehingga shell tetap berada di prompt (`state: 'shell'`) dan siap menerima perintah manual.

2. **Kompilasi & Packaging Native Addon `node-pty`**
   - **Risiko**: Versi ABI Node.js sistem (`v24.22.3`) berbeda dengan versi Node.js yang tertanam di dalam Electron. Selain itu, `node-pty` di macOS bergantung pada binary `spawn-helper` yang tidak boleh terkunci di dalam arsip `app.asar`.
   - **Mitigasi**:
     - Gunakan `@electron/rebuild` / `electron-builder install-app-deps` di script `postinstall`.
     - Konfigurasi `asarUnpack: ["**/node_modules/node-pty/**"]` pada `electron-builder.yml`.
     - Pastikan permission executable (`chmod +x`) pada `spawn-helper` tetap terjaga.

3. **Zombie Process & Port Nyangkut Saat Stop**
   - **Risiko**: Mematikan PID shell parent saja sering membiarkan child process (`vite`, `nodemon`, `uvicorn`, `next-server`) tetap hidup dan menahan port.
   - **Mitigasi**:
     - Lacak PID PTY (`ptyProcess.pid`).
     - Saat Stop, kirim `SIGTERM` ke process group / seluruh tree child process (`process.kill(-pid, 'SIGTERM')` dan fallback traversal `pgrep -P` jika diperlukan).
     - Beri grace period (misal 2–3 detik), lalu kirim `SIGKILL` jika proses belum keluar.
     - Kaitkan `stopAll()` ke event `app.on('before-quit')` dengan handler sinkron/terawait agar Electron tidak langsung keluar sebelum server dimatikan.

4. **Lag UI Saat 4 Server Mengeluarkan Log Besar Bersamaan**
   - **Risiko**: Mengirim setiap karakter `onData` sebagai pesan IPC terpisah akan membebani bridge Electron.
   - **Mitigasi**:
     - Lakukan **output batching** di Main Process (kumpulkan chunk per `serverId` dalam buffer kecil dan flush setiap ~16 ms atau batas ukuran tertentu, misal 32 KB).
     - Simpan **ring buffer** di Main Process (misal maksimal 2.000–5.000 baris per server) dan batasi `scrollback` di `xterm.js` (misal `5000`).

---

## 7. Roadmap Implementasi Per Wave

Kita akan mengeksekusi proyek secara bertahap agar setiap wave bisa diuji, dianalisis, dan disesuaikan sebelum lanjut ke wave berikutnya.

### Wave 1 — Scaffolding & Verifikasi Native `node-pty`
- **Target**: Proyek Electron + React + TypeScript + Tailwind CSS berdiri dan `node-pty` terbukti bisa berjalan di dalam Electron macOS.
- **Lingkup Pekerjaan**:
  - Setup `package.json`, `tsconfig.json`, `electron.vite.config.ts`, Tailwind CSS.
  - Setup `electron/main/index.ts`, `electron/preload/index.ts`, dan skeleton `src/App.tsx`.
  - Install `node-pty` dan jalankan rebuild untuk ABI Electron.
  - Uji coba 1 PTY shell dummy (`zsh`) dari Main ke Renderer via IPC.
- **Kriteria Selesai (DoD)**:
  - `npm run dev` membuka jendela aplikasi desktop macOS.
  - Output test command (misal `echo "hello"` / `uname -a`) tampil di UI lewat IPC tanpa error ABI/permission.

### Wave 2 — Core PTY Manager & Interactive Single Terminal (`xterm.js`)
- **Target**: Satu terminal interaktif penuh berfungsi sempurna dengan clean shutdown.
- **Lingkup Pekerjaan**:
  - Implementasi `shellEnv.ts` (resolver `PATH` macOS).
  - Implementasi `ptyManager.ts`: spawn, write, resize, ring buffer output, dan recursive/process-group kill.
  - Implementasi komponen `TerminalPane.tsx` menggunakan `@xterm/xterm` + `FitAddon` (auto-resize mengikuti ukuran panel).
  - Dukungan tombol Start, Stop, Restart, dan Clear untuk 1 server uji.
- **Kriteria Selesai (DoD)**:
  - Bisa menjalankan server dev sungguhan di dalam pane.
  - Bisa mengetik input interaktif (`Ctrl+C`, `rs`, perintah shell) dan warna ANSI tampil normal.
  - Menekan Stop mematikan server dan langsung membebaskan port-nya.

### Wave 3 — Multi-Server Grid (2x2), Batch Controls & Config Persistence
- **Target**: Masalah utama terselesaikan — 4 server berjalan dalam 1 layar dengan 1 klik dan konfigurasi tersimpan permanen.
- **Lingkup Pekerjaan**:
  - Implementasi `configStore.ts` + native macOS folder picker untuk `cwd`.
  - UI `Sidebar.tsx` + `ServerModal.tsx` (CRUD server + reorder urutan startup untuk 1 workspace).
  - UI `TerminalGrid.tsx`: mode **Grid 2x2** (4 terminal sekaligus), **Auto Grid**, dan **Tab/Focus Mode** (maximize 1 panel sementara).
  - Implementasi `TopBar.tsx` dengan **Start All**, **Stop All**, **Restart All**, serta opsi `startupDelayMs`.
  - Graceful cleanup saat jendela/aplikasi ditutup (`before-quit`).
- **Kriteria Selesai (DoD)**:
  - Bisa menyimpan konfigurasi 4 server berbeda, membuka ulang app dengan config tetap ada.
  - 1 klik **Start All** menyalakan semua 4 server dalam Grid 2x2.
  - 1 klik **Stop All** atau quit app mematikan seluruh 4 server dengan bersih.

### Wave 4 — Monitoring, Port Detection & macOS Quality of Life
- **Target**: Aplikasi nyaman dipakai harian untuk debugging & monitoring cepat.
- **Lingkup Pekerjaan**:
  - `portMonitor.ts`: deteksi port listening dari PID/child process (`lsof -Pan -p ... -iTCP -sTCP:LISTEN`) + badge klik-buka `localhost:port`.
  - Fitur terminal lanjutan: Search log (`SearchAddon`), Copy output, indikator status & uptime.
  - **macOS Menu Bar Tray** (`tray.ts`): ikon status bar atas untuk melihat status ringkas dan Start/Stop All tanpa membuka jendela utama.
  - Opsi *Auto-restart on crash* (opsional per server) dan notifikasi macOS jika ada server crash.
- **Kriteria Selesai (DoD)**:
  - Port aktif tiap server otomatis terdeteksi dan bisa diklik untuk membuka browser.
  - Kontrol dasar tersedia dari Menu Bar macOS.

### Wave 5 — Packaging macOS (`.app` / `.dmg`)
- **Target**: Aplikasi siap dipasang di `/Applications` dan dibuka langsung seperti aplikasi macOS normal.
- **Lingkup Pekerjaan**:
  - Konfigurasi `electron-builder.yml` (`asarUnpack` untuk `node-pty`, kategori Developer Tools, icon `.icns`).
  - Build bundle macOS (`npm run build:mac`).
  - Uji coba membuka `.app` hasil build langsung dari Finder/Applications (memastikan `PATH` login shell dan `node-pty` berjalan tanpa terminal bantuan).
- **Kriteria Selesai (DoD)**:
  - File `.app` berjalan mandiri dari Finder/Dock dan mampu menyalakan ke-4 server target dengan normal.

### Wave 6 — Resource Monitoring (CPU / RAM) & Custom Quick Snippets
- **Target**: Developer dapat memantau konsumsi CPU & RAM tiap server secara real-time serta menjalankan perintah rutin dalam 1 klik.
- **Lingkup Pekerjaan**:
  - Ekstrak `processTree.ts` sebagai shared helper `ps` agar `portMonitor.ts` dan `resourceMonitor.ts` tidak menduplikasi traversal PID tree.
  - Implementasi `resourceMonitor.ts`: agregasi `%cpu` dan `rss` (MB) per server PID tree via `ps -eo pid=,ppid=,%cpu=,rss=` tiap 3 detik saat server `running`, dengan noise threshold agar IPC tetap ringan.
  - Perbarui `configStore.ts` untuk menyimpan `snippets` per server dan global workspace.
  - UI `TerminalPane.tsx`: badge CPU % & RAM MB di header, serta Quick Snippets bar (1 klik kirim snippet ke shell, otomatis membuka shell jika masih `stopped`).
  - UI `ServerModal.tsx` & `GlobalSnippetsModal.tsx`: CRUD Quick Snippets per server dan global.
- **Kriteria Selesai (DoD)**:
  - Badge `CPU %` dan `RAM MB` tampil akurat saat server berjalan dan hilang saat berhenti.
  - Quick Snippets tersimpan permanen di JSON config dan bisa dieksekusi 1 klik di terminal.

### Wave 7 — Debugging & Monitoring Tools
- **Target**: Mempercepat investigasi error, konflik port, berbagi log debugging, dan backup konfigurasi workspace.
- **Lingkup Pekerjaan**:
  - **Tab & Sidebar Alert Badges**: Lacak crash, error log (`EADDRINUSE`, `Unhandled`, `FATAL`, `SyntaxError`), atau binding port baru pada server yang sedang tidak terlihat (di mode `Tabs` / `Focus`), lalu reset otomatis saat tab dibuka.
  - **Port Inspector & Kill Port (`PortInspectorModal.tsx`)**: Inspeksi seluruh port TCP *listening* di macOS (`lsof -Pan -iTCP -sTCP:LISTEN`) beserta PID, nama proses, dan tanda apakah milik WaalDeck atau proses luar, serta tombol **Kill Port** (`SIGTERM` → fallback `SIGKILL` dengan konfirmasi) untuk membebaskan port bentrok.
  - **Save Log to File (`.log`)**: Tombol ekspor ring buffer terminal (bersih ANSI) via native macOS `dialog.showSaveDialog` untuk kebutuhan debugging tim.
  - **Export / Import Config (`.json`)**: Backup & restore konfigurasi server + snippets via native macOS file dialog, tervalidasi melalui `normalizeWorkspaceConfig()`, dengan opsi **Replace** atau **Merge**.
- **Kriteria Selesai (DoD)**:
  - Error atau crash di tab tersembunyi langsung memunculkan indikator perhatian di Tab & Sidebar.
  - Port yang ditahan proses eksternal terlihat di Port Inspector dan bisa dibebaskan langsung dari UI.
  - Log terminal bisa disimpan ke file `.log`, dan konfigurasi workspace bisa diekspor serta diimpor ulang dengan aman.

---

## 8. Keputusan Desain yang Telah Disepakati
1. **Nama & Identitas App**: **WaalDeck** (`com.waaldeck.app`).
2. **Kebutuhan Profil Proyek**: **1 profil workspace** aktif untuk menjaga antarmuka tetap ringkas dan langsung ke daftar server, dengan struktur JSON (`WorkspaceConfig`) yang tetap rapi dan mudah diperluas jika dibutuhkan nanti.
3. **Urutan Startup**: Menggunakan **urutan daftar server** (dapat diatur naik/turun) dengan **`startupDelayMs` opsional (default `0 ms`)** — seluruh server langsung menyala cepat secara default, dan dapat diberi jeda per server apabila ada dependensi startup (misal backend/database sebelum frontend).
4. **Mode Terminal Interaktif**: Menggunakan **Persistent Interactive Shell** (`/bin/zsh -l`) — terminal tetap hidup di prompt `zsh` setelah `Ctrl+C` atau **Stop**, serta otomatis membuka `zsh` saat mengetik pada panel yang masih `STOPPED`. **Stop All** dan **Quit App** menutup seluruh PTY dan child process hingga bersih.
