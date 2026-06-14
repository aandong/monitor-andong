#!/usr/bin/env bash
#
# monitor-aandong — dashboard nvtop + htop dalam 1 layar (tmux)
# Fitur: layout flag, logging CSV, snapshot, alert suhu/power.
#
set -euo pipefail

# ─── Config (ubah di sini) ────────────────────────────────────────────────
TEMP_LIMIT=83                       # alert kalau GPU temp >= ini (°C)
POWER_LIMIT=270                     # alert kalau GPU power >= ini (W)
LOG_INTERVAL=10                     # tulis CSV tiap N detik (mode --log)
POLL_INTERVAL=5                     # loop status/alert tiap N detik
DEFAULT_LAYOUT=vertical             # vertical | horizontal
LOG_DIR="$HOME/monitor-aandong-logs"
SESSION="monitor-aandong"
# ──────────────────────────────────────────────────────────────────────────

VERSION="1.0.0"

# ─── Helper ───────────────────────────────────────────────────────────────
err()  { printf 'monitor-aandong: %s\n' "$1" >&2; }
die()  { err "$1"; exit 1; }

need() {
    command -v "$1" >/dev/null 2>&1 || die "perintah '$1' tidak ada. $2"
}

usage() {
    cat <<EOF
monitor-aandong v$VERSION — nvtop + htop, 1 perintah 1 layar.

PEMAKAIAN
  monitor-aandong [opsi]        Buka dashboard (default layout: $DEFAULT_LAYOUT)
  monitor-aandong snap          Snapshot 1x (nvidia-smi + top) ke file, lalu exit
  monitor-aandong --help        Tampilkan bantuan ini
  monitor-aandong --version     Tampilkan versi

OPSI DASHBOARD
  --vertical        nvtop atas, htop bawah   (default)
  --horizontal      nvtop kiri, htop kanan
  --log             Rekam stats GPU+CPU ke CSV ($LOG_DIR)
  --no-alert        Matikan pane status/alert

KELUAR
  Tekan  q  (atau Ctrl-b lalu d) untuk menutup semua sekaligus.

CONFIG (edit bagian atas script ini)
  TEMP_LIMIT=$TEMP_LIMIT°C   POWER_LIMIT=${POWER_LIMIT}W   LOG_INTERVAL=${LOG_INTERVAL}s
EOF
}

# ─── Subcommand: __status (dijalankan di dalam pane tmux) ──────────────────
# Argumen: $1 = do_log (1/0), $2 = do_alert (1/0), $3 = csv_file
run_status() {
    local do_log="$1" do_alert="$2" csv="$3"
    local last_log=0 now temp power util vmem_u vmem_t cpu ram_u ram_t
    local prev_total=0 prev_idle=0

    if [[ "$do_log" == "1" ]]; then
        mkdir -p "$(dirname "$csv")"
        echo "timestamp,gpu_util,gpu_temp,gpu_power,vram_used_mb,vram_total_mb,cpu_pct,ram_used_mb,ram_total_mb" >"$csv"
    fi

    # baseline CPU
    read -r prev_total prev_idle < <(_cpu_sample)

    while true; do
        now=$(date '+%Y-%m-%d %H:%M:%S')

        # GPU: util,temp,power,mem_used,mem_total
        local gpu
        gpu=$(nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,power.draw,memory.used,memory.total \
                --format=csv,noheader,nounits 2>/dev/null | head -n1)
        util=$(echo "$gpu"   | awk -F',' '{gsub(/ /,"",$1); print $1}')
        temp=$(echo "$gpu"   | awk -F',' '{gsub(/ /,"",$2); print $2}')
        power=$(echo "$gpu"  | awk -F',' '{gsub(/ /,"",$3); print $3}')
        vmem_u=$(echo "$gpu" | awk -F',' '{gsub(/ /,"",$4); print $4}')
        vmem_t=$(echo "$gpu" | awk -F',' '{gsub(/ /,"",$5); print $5}')

        # CPU% (delta /proc/stat)
        local cur_total cur_idle dt di
        read -r cur_total cur_idle < <(_cpu_sample)
        dt=$(( cur_total - prev_total )); di=$(( cur_idle - prev_idle ))
        if (( dt > 0 )); then
            cpu=$(awk "BEGIN{printf \"%.0f\", (1-$di/$dt)*100}")
        else
            cpu=0
        fi
        prev_total=$cur_total; prev_idle=$cur_idle

        # RAM (MB)
        read -r ram_u ram_t < <(free -m | awk '/^Mem:/{print $3, $2}')

        # status line
        local pow_int=${power%.*}
        clear
        printf '\033[1m monitor-aandong \033[0m  %s\n' "$now"
        printf ' GPU %3s%%  %3s°C  %sW  VRAM %s/%sMB   |   CPU %3s%%  RAM %s/%sMB\n' \
            "$util" "$temp" "$power" "$vmem_u" "$vmem_t" "$cpu" "$ram_u" "$ram_t"

        # alert
        if [[ "$do_alert" == "1" ]]; then
            local msg=""
            if [[ -n "$temp" ]] && (( temp >= TEMP_LIMIT )); then
                msg="GPU TEMP ${temp}°C >= ${TEMP_LIMIT}°C"
            fi
            if [[ -n "$pow_int" ]] && (( pow_int >= POWER_LIMIT )); then
                msg="${msg:+$msg | }GPU POWER ${power}W >= ${POWER_LIMIT}W"
            fi
            if [[ -n "$msg" ]]; then
                printf '\033[1;37;41m ⚠ ALERT: %s \033[0m\n' "$msg"
                printf '\a'
                tmux display-message "⚠ $msg" 2>/dev/null || true
                command -v notify-send >/dev/null 2>&1 && \
                    notify-send -u critical "monitor-aandong ALERT" "$msg" 2>/dev/null || true
            fi
        fi

        # logging
        if [[ "$do_log" == "1" ]]; then
            local epoch; epoch=$(date +%s)
            if (( epoch - last_log >= LOG_INTERVAL )); then
                echo "$now,$util,$temp,$power,$vmem_u,$vmem_t,$cpu,$ram_u,$ram_t" >>"$csv"
                last_log=$epoch
                printf ' \033[2mlog → %s\033[0m\n' "$csv"
            fi
        fi

        sleep "$POLL_INTERVAL"
    done
}

# baca total & idle jiffies dari /proc/stat (baris cpu agregat)
_cpu_sample() {
    awk '/^cpu /{
        total=0; for(i=2;i<=NF;i++) total+=$i;
        idle=$5+$6;            # idle + iowait
        print total, idle; exit
    }' /proc/stat
}

# ─── Subcommand: snap ─────────────────────────────────────────────────────
do_snap() {
    need nvidia-smi "Driver NVIDIA belum terpasang?"
    mkdir -p "$LOG_DIR"
    local f="$LOG_DIR/snap-$(date '+%Y%m%d-%H%M%S').txt"
    {
        echo "=== monitor-aandong snapshot @ $(date) ==="
        echo
        echo "----- nvidia-smi -----"
        nvidia-smi
        echo
        echo "----- top (sekali) -----"
        top -bn1 | head -20
    } >"$f"
    echo "Snapshot tersimpan: $f"
}

# ─── Dashboard ────────────────────────────────────────────────────────────
do_dashboard() {
    local layout="$1" do_log="$2" do_alert="$3"

    need tmux  "Install dulu: sudo apt install -y tmux"
    need nvtop "Install dulu: sudo snap install nvtop  (atau apt)"
    need htop  "Install dulu: sudo apt install -y htop"

    if tmux has-session -t "$SESSION" 2>/dev/null; then
        exec tmux attach -t "$SESSION"
    fi

    local csv=""
    [[ "$do_log" == "1" ]] && csv="$LOG_DIR/monitor-$(date '+%Y%m%d-%H%M%S').csv"

    local self; self=$(readlink -f "$0" 2>/dev/null || echo "$0")

    # pane 0 = nvtop
    tmux new-session -d -s "$SESSION" -n dash "nvtop"

    # pane status/alert: split kecil di bawah (selalu di bawah)
    # dulu split htop, lalu split strip status.
    if [[ "$layout" == "horizontal" ]]; then
        tmux split-window -h -t "$SESSION:dash" "htop"          # pane 1 = htop (kanan)
    else
        tmux split-window -v -t "$SESSION:dash" "htop"          # pane 1 = htop (bawah)
    fi

    if [[ "$do_alert" == "1" || "$do_log" == "1" ]]; then
        tmux split-window -v -t "$SESSION:dash" \
            "bash '$self' __status '$do_log' '$do_alert' '$csv'"
        tmux resize-pane -t "$SESSION:dash" -y 4                 # strip status tipis
    fi

    tmux select-pane -t "$SESSION:dash".0

    # keybind: q untuk kill semua
    tmux bind-key -n q kill-session
    tmux set-option -t "$SESSION" mouse on 2>/dev/null || true

    exec tmux attach -t "$SESSION"
}

# ─── Arg parsing ──────────────────────────────────────────────────────────
main() {
    # internal hook dari pane tmux
    if [[ "${1:-}" == "__status" ]]; then
        run_status "${2:-0}" "${3:-1}" "${4:-}"
        return
    fi

    local layout="$DEFAULT_LAYOUT" do_log=0 do_alert=1

    while [[ $# -gt 0 ]]; do
        case "$1" in
            snap)            do_snap; return ;;
            --vertical)      layout=vertical ;;
            --horizontal)    layout=horizontal ;;
            --log)           do_log=1 ;;
            --no-alert)      do_alert=0 ;;
            -h|--help)       usage; return ;;
            --version)       echo "monitor-aandong v$VERSION"; return ;;
            *)               die "opsi tidak dikenal: $1 (lihat --help)" ;;
        esac
        shift
    done

    do_dashboard "$layout" "$do_log" "$do_alert"
}

main "$@"
