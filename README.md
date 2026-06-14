# monitor-aandong

nvtop + htop dalam **1 perintah, 1 layar** (pakai tmux). Plus logging CSV, snapshot, dan alert suhu/power GPU.

## Install

```bash
bash install.sh
```

Installer akan: cek/install `tmux`, copy script ke `/usr/local/bin/monitor-aandong` (perlu sudo), cek dependensi (`nvtop`, `htop`, `nvidia-smi`).

## Pakai

```bash
monitor-aandong              # dashboard, layout default (atas-bawah)
monitor-aandong --vertical   # nvtop atas, htop bawah
monitor-aandong --horizontal # nvtop kiri, htop kanan
monitor-aandong --log        # dashboard + rekam CSV
monitor-aandong --no-alert   # matikan pane status/alert
monitor-aandong snap         # snapshot 1x (nvidia-smi + top) ke file, lalu exit
monitor-aandong --help
```

### Keluar

Tekan **`q`** (atau `Ctrl-b` lalu `d`) → semua panel tutup sekaligus.

## Layout

```
default (vertical)            --horizontal
+------------------+          +---------+--------+
|      nvtop       |          |         |        |
+------------------+          |  nvtop  |  htop  |
|      htop        |          |         |        |
+------------------+          +---------+--------+
| status / alert   |          | status / alert   |
+------------------+          +------------------+
```

Pane status muncul kalau alert aktif (default) atau `--log` dipakai.

## Logging

Mode `--log` menulis CSV tiap **10 detik** ke `~/monitor-aandong-logs/monitor-YYYYMMDD-HHMMSS.csv`.

Kolom:
```
timestamp,gpu_util,gpu_temp,gpu_power,vram_used_mb,vram_total_mb,cpu_pct,ram_used_mb,ram_total_mb
```

## Alert

Default nyala. Warning + beep (+ `notify-send` bila ada) saat:
- GPU temp ≥ **83 °C**, atau
- GPU power ≥ **270 W**

## Konfigurasi

Edit variabel di bagian atas `monitor-aandong.sh` (atau `/usr/local/bin/monitor-aandong` setelah install):

| Variabel | Default | Arti |
|---|---|---|
| `TEMP_LIMIT` | 83 | ambang alert suhu (°C) |
| `POWER_LIMIT` | 270 | ambang alert daya (W) |
| `LOG_INTERVAL` | 10 | jeda tulis CSV (detik) |
| `POLL_INTERVAL` | 5 | jeda refresh status/alert (detik) |
| `DEFAULT_LAYOUT` | vertical | layout default |
| `LOG_DIR` | `~/monitor-aandong-logs` | folder log & snapshot |

## Dependensi

`tmux`, `nvtop`, `htop`, `nvidia-smi` (driver NVIDIA).
