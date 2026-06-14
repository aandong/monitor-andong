#!/usr/bin/env bash
#
# Installer monitor-aandong → /usr/local/bin/monitor-aandong
#
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SRC_DIR/monitor-aandong.sh"
DEST="/usr/local/bin/monitor-aandong"

[[ -f "$SRC" ]] || { echo "Error: $SRC tidak ada." >&2; exit 1; }

echo "== Install monitor-aandong =="

# 1. tmux
if ! command -v tmux >/dev/null 2>&1; then
    echo "tmux belum ada → install via apt (perlu sudo)..."
    sudo apt update && sudo apt install -y tmux
else
    echo "tmux: OK ($(command -v tmux))"
fi

# 2. cek dependensi lain (warning saja)
for c in nvtop htop nvidia-smi; do
    if command -v "$c" >/dev/null 2>&1; then
        echo "$c: OK"
    else
        echo "PERINGATAN: '$c' belum ada — sebagian fitur tak jalan." >&2
    fi
done

# 3. copy ke /usr/local/bin
echo "Copy script → $DEST (perlu sudo)..."
sudo cp "$SRC" "$DEST"
sudo chmod +x "$DEST"

# 4. cek PATH
case ":$PATH:" in
    *":/usr/local/bin:"*) : ;;
    *) echo "PERINGATAN: /usr/local/bin tidak di PATH. Tambahkan ke ~/.bashrc:"
       echo '  export PATH="/usr/local/bin:$PATH"' ;;
esac

echo
echo "Selesai. Coba:"
echo "  monitor-aandong --help"
echo "  monitor-aandong            # dashboard"
echo "  monitor-aandong --log      # + rekam CSV"
echo "  monitor-aandong snap       # snapshot 1x"
