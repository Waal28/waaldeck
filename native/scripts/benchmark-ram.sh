#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NATIVE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$NATIVE_DIR/.." && pwd)"

NATIVE_APP="${1:-/Applications/WaalDeck.app}"
ELECTRON_APP="${2:-}"

CONFIG_DIR="$HOME/Library/Application Support/WaalDeck"
CONFIG_FILE="$CONFIG_DIR/waaldeck-config.json"

if [[ ! -d "$NATIVE_APP" && -d "$NATIVE_DIR/dist/WaalDeck.app" ]]; then
  NATIVE_APP="$NATIVE_DIR/dist/WaalDeck.app"
fi
if [[ ! -d "$NATIVE_APP" ]]; then
  echo "Error: Native app not found at $NATIVE_APP (run 'make install' or 'make package' first)" >&2
  exit 1
fi

BACKUP_FILE=""
if [[ -f "$CONFIG_FILE" ]]; then
  BACKUP_FILE="$(mktemp)"
  cp "$CONFIG_FILE" "$BACKUP_FILE"
fi

cleanup() {
  pkill -x WaalDeck >/dev/null 2>&1 || true
  pkill -f "WaalDeck Helper" >/dev/null 2>&1 || true
  pkill -f "http\.server 1940[1-5]" >/dev/null 2>&1 || true
  if [[ -n "$BACKUP_FILE" && -f "$BACKUP_FILE" ]]; then
    mkdir -p "$CONFIG_DIR"
    cp "$BACKUP_FILE" "$CONFIG_FILE"
    rm -f "$BACKUP_FILE"
  else
    rm -f "$CONFIG_FILE"
  fi
}
trap cleanup EXIT

mkdir -p "$CONFIG_DIR"
cat > "$CONFIG_FILE" <<'JSON'
{
  "layout": "grid2x2",
  "servers": [
    { "id": "bench-1", "name": "Bench Srv 1", "cwd": "/tmp", "command": "/usr/bin/python3 -m http.server 19401 --bind 127.0.0.1", "autoStart": false, "startupDelayMs": 0, "color": "emerald" },
    { "id": "bench-2", "name": "Bench Srv 2", "cwd": "/tmp", "command": "/usr/bin/python3 -m http.server 19402 --bind 127.0.0.1", "autoStart": false, "startupDelayMs": 100, "color": "sky" },
    { "id": "bench-3", "name": "Bench Srv 3", "cwd": "/tmp", "command": "/usr/bin/python3 -m http.server 19403 --bind 127.0.0.1", "autoStart": false, "startupDelayMs": 100, "color": "violet" },
    { "id": "bench-4", "name": "Bench Srv 4", "cwd": "/tmp", "command": "/usr/bin/python3 -m http.server 19404 --bind 127.0.0.1", "autoStart": false, "startupDelayMs": 100, "color": "amber" },
    { "id": "bench-5", "name": "Bench Srv 5", "cwd": "/tmp", "command": "/usr/bin/python3 -m http.server 19405 --bind 127.0.0.1", "autoStart": false, "startupDelayMs": 100, "color": "rose" }
  ],
  "snippets": []
}
JSON

measure_app() {
  local label="$1"
  local app_path="$2"

  pkill -x WaalDeck >/dev/null 2>&1 || true
  pkill -f "WaalDeck Helper" >/dev/null 2>&1 || true
  sleep 0.8

  local start_ms
  start_ms=$(/usr/bin/python3 -c 'import time; print(int(time.time()*1000))')

  open -n -a "$app_path"

  # Wait until main app process is registered in LaunchServices / ps
  /usr/bin/python3 - "$app_path" <<'PY'
import subprocess, sys, time
app_path = sys.argv[1]
deadline = time.time() + 15.0
while time.time() < deadline:
    out = subprocess.check_output(["ps", "-axo", "pid,comm"], text=True)
    if any(app_path in line for line in out.splitlines()):
        sys.exit(0)
    time.sleep(0.05)
sys.exit(1)
PY

  local proc_ready_ms
  proc_ready_ms=$(/usr/bin/python3 -c 'import time; print(int(time.time()*1000))')
  local launch_ms=$((proc_ready_ms - start_ms))

  # Let UI, WebView/Metal renderer, and background monitors settle for 4s
  sleep 4.0

  /usr/bin/python3 - "$label" "$app_path" "$launch_ms" <<'PY'
import subprocess, sys, re, os

label, app_path, launch_ms = sys.argv[1], sys.argv[2], int(sys.argv[3])
out = subprocess.check_output(["ps", "-axo", "pid,ppid,rss,comm"], text=True)
rows = []
for line in out.splitlines()[1:]:
    parts = line.strip().split(None, 3)
    if len(parts) < 4:
        continue
    pid, ppid, rss_kb, comm = int(parts[0]), int(parts[1]), int(parts[2]), parts[3]
    rows.append((pid, ppid, rss_kb, comm))

host_pids = [r for r in rows if app_path in r[3]]
total_rss_kb = sum(r[2] for r in host_pids)
proc_count = len(host_pids)

total_footprint_mb = 0.0
footprint_ok = True
details = []
for pid, _, rss_kb, comm in host_pids:
    name = os.path.basename(comm)
    fp_mb = None
    try:
        fp_out = subprocess.check_output(["footprint", str(pid)], text=True, stderr=subprocess.DEVNULL)
        m = re.search(r"Footprint:\s+([\d.]+)\s+([KMG]B|bytes)", fp_out)
        if m:
            val = float(m.group(1))
            unit = m.group(2)
            if unit == "GB":
                fp_mb = val * 1024.0
            elif unit == "MB":
                fp_mb = val
            elif unit == "KB":
                fp_mb = val / 1024.0
            else:
                fp_mb = val / (1024.0 * 1024.0)
            total_footprint_mb += fp_mb
    except Exception:
        footprint_ok = False
    details.append((name, pid, rss_kb / 1024.0, fp_mb))

rss_mb = total_rss_kb / 1024.0
if footprint_ok and total_footprint_mb > 0:
    print(f"{label}: launch={launch_ms} ms | procs={proc_count} | RSS={rss_mb:.1f} MB | PhysFootprint={total_footprint_mb:.1f} MB")
else:
    print(f"{label}: launch={launch_ms} ms | procs={proc_count} | RSS={rss_mb:.1f} MB")
for name, pid, r_mb, f_mb in details:
    fp_str = f", footprint={f_mb:.1f} MB" if f_mb is not None else ""
    print(f"  - {name} (pid {pid}): RSS={r_mb:.1f} MB{fp_str}")
PY

  pkill -x WaalDeck >/dev/null 2>&1 || true
  pkill -f "WaalDeck Helper" >/dev/null 2>&1 || true
  sleep 1.0
}

echo "=== WaalDeck 5-Server Workspace Benchmark (Bundle + RAM + Startup) ==="
if [[ -n "$ELECTRON_APP" && -d "$ELECTRON_APP" ]]; then
  du -sh "$ELECTRON_APP" "$NATIVE_APP"
  echo ""
  measure_app "Electron (WaalDeck)" "$ELECTRON_APP"
  echo ""
else
  du -sh "$NATIVE_APP"
  echo ""
fi
measure_app "Swift Native (WaalDeck)" "$NATIVE_APP"
