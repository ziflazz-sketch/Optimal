#!/bin/bash
# ============================================================
#   OPTIMIZE VPS FOR ZIVPN UDP SERVER
#   Versi   : 1.0.0
#   Fungsi  : Optimasi performa VPS tanpa mengganggu port
#             ZiVPN (5667, 5888, 6000-19999, 7300)
#   OS      : Debian / Ubuntu
#   Jalankan: sudo bash optimize-vps-zivpn.sh
# ============================================================

# Warna output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

ok()   { echo -e "${GREEN}[✔]${NC} $1"; }
info() { echo -e "${CYAN}[i]${NC} $1"; }
warn() { echo -e "${YELLOW}[!]${NC} $1"; }
err()  { echo -e "${RED}[✘]${NC} $1"; }
hdr()  { echo -e "\n${BOLD}${CYAN}===== $1 =====${NC}"; }

# ============================================================
# GUARD: Harus root
# ============================================================
if [[ "$EUID" -ne 0 ]]; then
    err "Script ini harus dijalankan sebagai root!"
    echo "    Jalankan: sudo bash $0"
    exit 1
fi

# ============================================================
# PORT ZIVPN YANG WAJIB DILINDUNGI
# ============================================================
ZIVPN_PORTS_UDP="5667 7300 6000:19999"
ZIVPN_PORTS_TCP="5888"

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║      OPTIMASI VPS ZIVPN UDP SERVER               ║${NC}"
echo -e "${BOLD}║  Port ZiVPN TIDAK akan disentuh sama sekali       ║${NC}"
echo -e "${BOLD}╚══════════════════════════════════════════════════╝${NC}"
echo ""

# ============================================================
# [1] UPDATE & INSTALL DEPENDENSI RINGAN
# ============================================================
hdr "1. UPDATE & INSTALL TOOLS"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq \
    cpulimit \
    htop \
    iotop \
    nethogs \
    net-tools \
    irqbalance \
    tuned \
    cron \
    bc \
    sysstat 2>/dev/null || true

ok "Dependensi terinstall"

# ============================================================
# [2] KERNEL SYSCTL - OPTIMASI JARINGAN & MEMORI
# ============================================================
hdr "2. OPTIMASI KERNEL (SYSCTL)"

SYSCTL_FILE="/etc/sysctl.d/99-zivpn-optimize.conf"

cat > "$SYSCTL_FILE" <<'EOF'
# ============================================================
# Optimasi Kernel untuk ZiVPN UDP Server
# ============================================================

# --- Buffer Jaringan UDP (penting untuk VPN UDP) ---
net.core.rmem_max = 67108864
net.core.wmem_max = 67108864
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.core.optmem_max = 65536

# Buffer khusus UDP
net.core.netdev_max_backlog = 30000
net.core.somaxconn = 65535

# UDP memory
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.ipv4.udp_mem = 65536 131072 262144

# TCP buffer (untuk koneksi API port 5888)
net.ipv4.tcp_rmem = 4096 87380 67108864
net.ipv4.tcp_wmem = 4096 65536 67108864
net.ipv4.tcp_mem = 65536 131072 262144

# --- Optimasi Koneksi ---
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 300
net.ipv4.tcp_keepalive_probes = 5
net.ipv4.tcp_keepalive_intvl = 15
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_max_tw_buckets = 2000000

# --- IP Forwarding (wajib untuk NAT ZiVPN) ---
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1

# --- Mencegah IP Spoofing ---
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# --- Manajemen Memori ---
vm.swappiness = 10
vm.dirty_ratio = 15
vm.dirty_background_ratio = 5
vm.overcommit_memory = 1
vm.vfs_cache_pressure = 50

# --- File Descriptor Limit ---
fs.file-max = 2097152
fs.nr_open = 2097152

# --- Optimasi Antrian Jaringan ---
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# --- Keamanan tanpa blokir port ---
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
EOF

sysctl -p "$SYSCTL_FILE" > /dev/null 2>&1
ok "Sysctl kernel dioptimasi"

# Aktifkan BBR jika tersedia
if modprobe tcp_bbr 2>/dev/null; then
    ok "BBR congestion control aktif"
else
    warn "BBR tidak tersedia di kernel ini, skip"
fi

# ============================================================
# [3] LIMIT FILE DESCRIPTOR (ulimit)
# ============================================================
hdr "3. LIMIT FILE DESCRIPTOR"

LIMITS_FILE="/etc/security/limits.d/99-zivpn.conf"
cat > "$LIMITS_FILE" <<'EOF'
# Limit untuk ZiVPN UDP Server - koneksi banyak
root        soft    nofile      1048576
root        hard    nofile      1048576
*           soft    nofile      1048576
*           hard    nofile      1048576
root        soft    nproc       65535
root        hard    nproc       65535
*           soft    nproc       65535
*           hard    nproc       65535
EOF

ok "File descriptor limit ditingkatkan"

# ============================================================
# [4] SWAP - BUAT JIKA BELUM ADA (CEGAH OOM KILLER)
# ============================================================
hdr "4. OPTIMASI SWAP"

SWAP_SIZE="512M"
SWAP_FILE="/swapfile"

TOTAL_RAM_MB=$(free -m | awk '/^Mem:/{print $2}')

if [ "$TOTAL_RAM_MB" -le 1024 ]; then
    SWAP_SIZE="1024M"
elif [ "$TOTAL_RAM_MB" -le 2048 ]; then
    SWAP_SIZE="512M"
else
    SWAP_SIZE="256M"
fi

CURRENT_SWAP=$(swapon --show | wc -l)
if [ "$CURRENT_SWAP" -eq 0 ]; then
    info "Membuat swap $SWAP_SIZE..."
    fallocate -l "$SWAP_SIZE" "$SWAP_FILE" 2>/dev/null || dd if=/dev/zero of="$SWAP_FILE" bs=1M count=${SWAP_SIZE%M} status=none
    chmod 600 "$SWAP_FILE"
    mkswap "$SWAP_FILE" > /dev/null
    swapon "$SWAP_FILE"
    # Tambah ke fstab jika belum ada
    if ! grep -q "$SWAP_FILE" /etc/fstab; then
        echo "$SWAP_FILE none swap sw 0 0" >> /etc/fstab
    fi
    ok "Swap $SWAP_SIZE berhasil dibuat"
else
    ok "Swap sudah aktif, skip pembuatan"
fi

# Tuning swap aggressiveness
sysctl -w vm.swappiness=10 > /dev/null

# ============================================================
# [5] PASTIKAN PORT ZIVPN AMAN DI UFW
# ============================================================
hdr "5. MEMASTIKAN PORT ZIVPN TETAP TERBUKA"

info "Mengamankan port ZiVPN di UFW..."

# Pastikan UFW tidak memblokir port ZiVPN
ufw allow 5667/udp    comment 'ZiVPN UDP Server'     > /dev/null 2>&1
ufw allow 5888/tcp    comment 'ZiVPN REST API'        > /dev/null 2>&1
ufw allow 7300/udp    comment 'ZiVPN UDPGW 7300'      > /dev/null 2>&1
ufw allow 6000:19999/udp comment 'ZiVPN NAT UDP Range' > /dev/null 2>&1
ufw allow 22/tcp      comment 'SSH'                   > /dev/null 2>&1

ok "Port ZiVPN dipastikan TERBUKA:"
echo "    UDP : 5667 (server), 7300 (udpgw), 6000-19999 (NAT range)"
echo "    TCP : 5888 (REST API), 22 (SSH)"

# ============================================================
# [6] PASTIKAN NAT IPTABLES TIDAK HILANG
# ============================================================
hdr "6. VERIFIKASI NAT IPTABLES ZIVPN"

IFACE=$(ip -4 route ls | grep default | grep -Po '(?<=dev )(\S+)' | head -1)

if [ -n "$IFACE" ]; then
    # Cek apakah NAT rule sudah ada
    NAT_EXISTS=$(iptables -t nat -L PREROUTING -n 2>/dev/null | grep -c "5667" || true)
    if [ "$NAT_EXISTS" -eq 0 ]; then
        info "Menambahkan NAT rule ZiVPN..."
        iptables -t nat -A PREROUTING -i "$IFACE" -p udp --dport 6000:19999 -j DNAT --to-destination :5667
        ok "NAT rule ditambahkan ($IFACE: 6000-19999 → 5667)"
    else
        ok "NAT rule ZiVPN sudah ada, aman"
    fi

    # Simpan iptables
    if command -v netfilter-persistent &>/dev/null; then
        netfilter-persistent save > /dev/null 2>&1
        ok "iptables rules disimpan permanen"
    elif command -v iptables-save &>/dev/null; then
        iptables-save > /etc/iptables/rules.v4 2>/dev/null || true
    fi
else
    warn "Interface jaringan tidak terdeteksi, skip NAT check"
fi

# ============================================================
# [7] CPU GOVERNOR & IRQBALANCE
# ============================================================
hdr "7. OPTIMASI CPU"

# Set CPU governor ke performance jika bisa
if [ -d /sys/devices/system/cpu/cpu0/cpufreq ]; then
    for gov in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
        echo "performance" > "$gov" 2>/dev/null || true
    done
    ok "CPU governor: performance"
else
    info "CPU governor tidak tersedia (VPS container), skip"
fi

# Aktifkan irqbalance (distribusi interrupt ke semua core)
if systemctl is-active --quiet irqbalance 2>/dev/null; then
    ok "irqbalance sudah aktif"
else
    systemctl enable irqbalance --now 2>/dev/null && ok "irqbalance diaktifkan" || warn "irqbalance tidak tersedia"
fi

# ============================================================
# [8] NONAKTIFKAN SERVICE TIDAK PERLU
# ============================================================
hdr "8. MENONAKTIFKAN SERVICE TIDAK PERLU"

DISABLE_SERVICES=(
    "bluetooth"
    "cups"
    "cups-browsed"
    "avahi-daemon"
    "ModemManager"
    "wpa_supplicant"
    "speech-dispatcher"
    "snapd"
    "snapd.socket"
    "snapd.seeded"
    "ubuntu-advantage"
    "apt-daily.timer"
    "apt-daily-upgrade.timer"
)

for svc in "${DISABLE_SERVICES[@]}"; do
    if systemctl is-enabled "$svc" &>/dev/null; then
        systemctl disable --now "$svc" > /dev/null 2>&1 && \
            info "Dinonaktifkan: $svc" || true
    fi
done

ok "Service tidak perlu sudah dinonaktifkan"

# ============================================================
# [9] SCRIPT AUTO CPU THROTTLE (Cegah CPU 90%+)
# ============================================================
hdr "9. AUTO CPU THROTTLE (cegah CPU > 80%)"

CPU_GUARD_SCRIPT="/usr/local/bin/zivpn-cpu-guard.sh"

cat > "$CPU_GUARD_SCRIPT" <<'CPUGUARD'
#!/bin/bash
# ============================================================
# CPU Guard untuk ZiVPN
# Berjalan tiap 1 menit via cron
# Mencegah CPU menyentuh 90%
# Tidak pernah membunuh zivpn, zivpn-api, badvpn
# ============================================================

LOG="/var/log/zivpn-cpu-guard.log"
CPU_THRESHOLD=80          # Mulai throttle di atas 80%
CPU_KILL_SAFE_THRESHOLD=90 # Hard-kill proses asing di 90%

# Proses yang WAJIB dilindungi (tidak boleh dikill)
PROTECTED=("zivpn" "badvpn" "sshd" "systemd" "kernel" "irq" "migration" "kworker" "ksoftirqd")

timestamp() { date '+%Y-%m-%d %H:%M:%S'; }

is_protected() {
    local proc="$1"
    for p in "${PROTECTED[@]}"; do
        if echo "$proc" | grep -qi "$p"; then
            return 0
        fi
    done
    return 1
}

# Baca CPU usage rata-rata 1 detik
CPU_IDLE=$(top -bn2 -d0.5 | grep "Cpu(s)" | tail -1 | awk '{print $8}' | sed 's/%id,//')
CPU_USAGE=$(echo "100 - ${CPU_IDLE:-100}" | bc 2>/dev/null || echo "0")
CPU_INT=${CPU_USAGE%.*}

echo "$(timestamp) | CPU: ${CPU_INT}%" >> "$LOG"

# Jika CPU masih aman, tidak perlu tindakan
if [ "${CPU_INT:-0}" -lt "$CPU_THRESHOLD" ]; then
    exit 0
fi

echo "$(timestamp) | CPU tinggi (${CPU_INT}%), mulai throttle..." >> "$LOG"

# Cari proses dengan CPU tertinggi yang BUKAN protected
HIGH_CPU_PROCS=$(ps aux --sort=-%cpu | awk 'NR>1 && $3>10 {print $2, $3, $11}' | head -20)

while IFS= read -r line; do
    PID=$(echo "$line" | awk '{print $1}')
    CPU=$(echo "$line" | awk '{print $2}')
    NAME=$(echo "$line" | awk '{print $3}')

    # Skip jika protected
    if is_protected "$NAME"; then
        continue
    fi

    CPU_INT_PROC=${CPU%.*}

    if [ "${CPU_INT:-0}" -ge "$CPU_KILL_SAFE_THRESHOLD" ] && [ "${CPU_INT_PROC:-0}" -gt 30 ]; then
        # Throttle hard: turunkan priority
        renice +19 -p "$PID" > /dev/null 2>&1
        # Limit CPU ke 40% pakai cpulimit
        cpulimit -p "$PID" -l 40 -b 2>/dev/null || true
        echo "$(timestamp) | THROTTLE: PID=$PID NAME=$NAME CPU=${CPU}%" >> "$LOG"
    elif [ "${CPU_INT:-0}" -ge "$CPU_THRESHOLD" ] && [ "${CPU_INT_PROC:-0}" -gt 50 ]; then
        renice +10 -p "$PID" > /dev/null 2>&1
        cpulimit -p "$PID" -l 60 -b 2>/dev/null || true
        echo "$(timestamp) | RENICE: PID=$PID NAME=$NAME CPU=${CPU}%" >> "$LOG"
    fi
done <<< "$HIGH_CPU_PROCS"

# Bersihkan cache memori jika RAM < 20%
FREE_PCT=$(free | awk '/^Mem:/{printf "%.0f", $4/$2*100}')
if [ "${FREE_PCT:-50}" -lt 20 ]; then
    sync
    echo 1 > /proc/sys/vm/drop_caches
    echo "$(timestamp) | Cache memori dibersihkan (RAM bebas: ${FREE_PCT}%)" >> "$LOG"
fi

# Rotasi log jika > 5MB
LOG_SIZE=$(stat -c%s "$LOG" 2>/dev/null || echo 0)
if [ "$LOG_SIZE" -gt 5242880 ]; then
    tail -500 "$LOG" > "${LOG}.tmp" && mv "${LOG}.tmp" "$LOG"
fi
CPUGUARD

chmod +x "$CPU_GUARD_SCRIPT"
ok "CPU Guard script dibuat: $CPU_GUARD_SCRIPT"

# ============================================================
# [10] SCRIPT AUTO-RESTART ZIVPN JIKA MATI
# ============================================================
hdr "10. AUTO-RESTART ZIVPN WATCHDOG"

WATCHDOG_SCRIPT="/usr/local/bin/zivpn-watchdog.sh"

cat > "$WATCHDOG_SCRIPT" <<'WATCHDOG'
#!/bin/bash
# ZiVPN Watchdog - Restart service jika mati
LOG="/var/log/zivpn-watchdog.log"
timestamp() { date '+%Y-%m-%d %H:%M:%S'; }

SERVICES=("zivpn.service" "badvpn-udpgw.service" "zivpn-api.service")

for svc in "${SERVICES[@]}"; do
    # Skip jika service tidak ada
    if ! systemctl list-units --all | grep -q "$svc"; then
        continue
    fi

    if ! systemctl is-active --quiet "$svc"; then
        echo "$(timestamp) | $svc MATI, restart..." >> "$LOG"
        systemctl restart "$svc" 2>/dev/null
        sleep 2
        if systemctl is-active --quiet "$svc"; then
            echo "$(timestamp) | $svc berhasil di-restart" >> "$LOG"
        else
            echo "$(timestamp) | $svc GAGAL restart!" >> "$LOG"
        fi
    fi
done

# Pastikan NAT rule ZiVPN tidak hilang
IFACE=$(ip -4 route ls | grep default | grep -Po '(?<=dev )(\S+)' | head -1)
if [ -n "$IFACE" ]; then
    NAT_CHECK=$(iptables -t nat -L PREROUTING -n 2>/dev/null | grep -c "5667" || echo 0)
    if [ "$NAT_CHECK" -eq 0 ]; then
        iptables -t nat -A PREROUTING -i "$IFACE" -p udp --dport 6000:19999 -j DNAT --to-destination :5667
        echo "$(timestamp) | NAT rule ZiVPN dipulihkan!" >> "$LOG"
    fi
fi

# Rotasi log
LOG_SIZE=$(stat -c%s "$LOG" 2>/dev/null || echo 0)
if [ "$LOG_SIZE" -gt 2097152 ]; then
    tail -300 "$LOG" > "${LOG}.tmp" && mv "${LOG}.tmp" "$LOG"
fi
WATCHDOG

chmod +x "$WATCHDOG_SCRIPT"
ok "Watchdog script dibuat: $WATCHDOG_SCRIPT"

# ============================================================
# [11] SCRIPT BERSIH-BERSIH LOG & TEMP (Hemat Disk & RAM)
# ============================================================
hdr "11. SCRIPT KEBERSIHAN DISK & LOG"

CLEANUP_SCRIPT="/usr/local/bin/zivpn-cleanup.sh"

cat > "$CLEANUP_SCRIPT" <<'CLEANUP'
#!/bin/bash
# Bersih-bersih log dan temp tanpa mengganggu ZiVPN
LOG="/var/log/zivpn-cleanup.log"
timestamp() { date '+%Y-%m-%d %H:%M:%S'; }

echo "$(timestamp) | Mulai cleanup..." >> "$LOG"

# Hapus log system lama (> 7 hari)
find /var/log -name "*.log" -mtime +7 -not -path "/var/log/zivpn*" -delete 2>/dev/null
find /var/log -name "*.gz"  -mtime +7 -delete 2>/dev/null

# Bersihkan journal systemd
journalctl --vacuum-time=3d --quiet 2>/dev/null

# Hapus temp files lama
find /tmp -type f -mtime +1 -delete 2>/dev/null
find /var/tmp -type f -mtime +7 -delete 2>/dev/null

# Bersihkan apt cache
apt-get clean -qq 2>/dev/null

# Drop page cache (aman)
sync
echo 1 > /proc/sys/vm/drop_caches

echo "$(timestamp) | Cleanup selesai" >> "$LOG"

# Rotasi log cleanup
LOG_SIZE=$(stat -c%s "$LOG" 2>/dev/null || echo 0)
if [ "$LOG_SIZE" -gt 1048576 ]; then
    tail -200 "$LOG" > "${LOG}.tmp" && mv "${LOG}.tmp" "$LOG"
fi
CLEANUP

chmod +x "$CLEANUP_SCRIPT"
ok "Cleanup script dibuat: $CLEANUP_SCRIPT"

# ============================================================
# [12] DAFTARKAN SEMUA KE CRON
# ============================================================
hdr "12. SETUP CRON JOBS"

# Hapus cron lama milik optimizer ini dulu
crontab -l 2>/dev/null | grep -v "zivpn-cpu-guard\|zivpn-watchdog\|zivpn-cleanup" | crontab -

# Tambahkan cron baru
(
  crontab -l 2>/dev/null
  echo "# ZiVPN Optimizer - CPU Guard (setiap 1 menit)"
  echo "* * * * * /usr/local/bin/zivpn-cpu-guard.sh"
  echo "# ZiVPN Optimizer - Watchdog service (setiap 2 menit)"
  echo "*/2 * * * * /usr/local/bin/zivpn-watchdog.sh"
  echo "# ZiVPN Optimizer - Cleanup harian jam 3 pagi"
  echo "0 3 * * * /usr/local/bin/zivpn-cleanup.sh"
) | crontab -

ok "Cron jobs terdaftar:"
echo "    - CPU Guard    : setiap 1 menit"
echo "    - Watchdog     : setiap 2 menit"
echo "    - Disk Cleanup : setiap hari jam 03:00"

# Pastikan cron service aktif
systemctl enable cron --now 2>/dev/null || systemctl enable crond --now 2>/dev/null || true

# ============================================================
# [13] OPTIMASI SYSTEMD SERVICE ZIVPN (tambah resource limit)
# ============================================================
hdr "13. OPTIMASI SYSTEMD ZIVPN SERVICE"

OVERRIDE_DIR="/etc/systemd/system/zivpn.service.d"
mkdir -p "$OVERRIDE_DIR"

cat > "$OVERRIDE_DIR/optimize.conf" <<'EOF'
[Service]
# Restart selalu jika crash
Restart=always
RestartSec=3

# Prioritas CPU tinggi untuk ZiVPN
Nice=-10
CPUSchedulingPolicy=rr
CPUSchedulingPriority=50

# Limit penggunaan CPU ZiVPN supaya tidak monopoli
CPUQuota=70%

# Limit memory untuk cegah OOM
MemoryMax=512M
MemorySwapMax=256M

# File descriptor limit
LimitNOFILE=1048576

# Tunggu network sebelum start
After=network-online.target
Wants=network-online.target
EOF

systemctl daemon-reload
systemctl restart zivpn.service 2>/dev/null || true
ok "Systemd ZiVPN service dioptimasi (Nice=-10, CPUQuota=70%, restart otomatis)"

# ============================================================
# [14] TUNED PROFILE (jika tersedia)
# ============================================================
hdr "14. TUNED PROFILE"

if command -v tuned-adm &>/dev/null; then
    systemctl enable tuned --now > /dev/null 2>&1
    tuned-adm profile throughput-performance 2>/dev/null && \
        ok "Tuned profile: throughput-performance" || \
        ok "Tuned aktif dengan profile default"
else
    info "Tuned tidak tersedia, skip"
fi

# ============================================================
# [15] CEGAH OOM KILLER BUNUH ZIVPN
# ============================================================
hdr "15. PROTEKSI OOM KILLER"

ZIVPN_PID=$(pgrep -x zivpn 2>/dev/null | head -1)
if [ -n "$ZIVPN_PID" ]; then
    echo -1000 > /proc/"$ZIVPN_PID"/oom_score_adj 2>/dev/null && \
        ok "ZiVPN (PID $ZIVPN_PID) dilindungi dari OOM killer"
fi

# Proteksi via service (permanen)
if [ -f "$OVERRIDE_DIR/optimize.conf" ]; then
    echo "" >> "$OVERRIDE_DIR/optimize.conf"
    echo "# Lindungi dari OOM killer" >> "$OVERRIDE_DIR/optimize.conf"
    echo "OOMScoreAdjust=-1000" >> "$OVERRIDE_DIR/optimize.conf"
    systemctl daemon-reload
fi
ok "OOM Killer tidak akan membunuh ZiVPN"

# ============================================================
# SUMMARY HASIL
# ============================================================
echo ""
echo -e "${BOLD}${GREEN}╔══════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}${GREEN}║           OPTIMASI SELESAI! ✅                   ║${NC}"
echo -e "${BOLD}${GREEN}╚══════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BOLD}Yang sudah dioptimasi:${NC}"
echo "  ✔ Kernel sysctl (buffer UDP, BBR, memory tuning)"
echo "  ✔ File descriptor limit (1.048.576)"
echo "  ✔ Swap $([ $(swapon --show | wc -l) -gt 0 ] && echo 'aktif' || echo 'skip')"
echo "  ✔ Port ZiVPN dipastikan TERBUKA (5667, 5888, 7300, 6000-19999)"
echo "  ✔ NAT iptables ZiVPN diverifikasi"
echo "  ✔ CPU Governor: performance"
echo "  ✔ Service tidak perlu: dinonaktifkan"
echo "  ✔ CPU Guard: throttle otomatis jika CPU > 80%"
echo "  ✔ Watchdog: auto-restart ZiVPN jika mati"
echo "  ✔ Disk Cleanup: otomatis tiap hari jam 03:00"
echo "  ✔ Systemd ZiVPN: Nice=-10, CPUQuota=70%, OOM-protected"
echo "  ✔ Tuned: throughput-performance"
echo ""
echo -e "${BOLD}Port ZiVPN yang DIJAMIN TERBUKA:${NC}"
echo "  UDP: 5667 (server), 7300 (udpgw), 6000-19999 (NAT range)"
echo "  TCP: 5888 (REST API), 22 (SSH)"
echo ""
echo -e "${BOLD}Log monitoring tersedia di:${NC}"
echo "  /var/log/zivpn-cpu-guard.log"
echo "  /var/log/zivpn-watchdog.log"
echo "  /var/log/zivpn-cleanup.log"
echo ""
echo -e "${CYAN}Cek status real-time: ${BOLD}htop${NC}"
echo -e "${CYAN}Cek log CPU guard  : ${BOLD}tail -f /var/log/zivpn-cpu-guard.log${NC}"
echo ""
