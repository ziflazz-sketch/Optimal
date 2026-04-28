# Optimal VPS ZiVPN UDP Server

Script optimasi VPS untuk server **ZiVPN UDP** berbasis **Debian / Ubuntu**.

Script ini dibuat untuk meningkatkan performa VPS, menjaga service ZiVPN tetap aktif, mengoptimalkan jaringan UDP, memperkuat NAT, serta memastikan port penting ZiVPN tidak terganggu.

Repository:

```bash
https://github.com/ziflazz-sketch/Optimal.git
```

---

## Fitur Utama

- Optimasi kernel `sysctl`
- Optimasi buffer UDP untuk ZiVPN
- Mengaktifkan IP Forwarding untuk NAT
- Mengaktifkan BBR jika tersedia
- Meningkatkan limit file descriptor
- Membuat swap otomatis jika belum ada
- Menjaga port ZiVPN tetap terbuka
- Verifikasi NAT iptables ZiVPN
- Optimasi CPU governor
- Mengaktifkan `irqbalance`
- Menonaktifkan service yang tidak diperlukan
- CPU Guard otomatis jika CPU tinggi
- Watchdog auto-restart ZiVPN jika service mati
- Cleanup log dan temporary file otomatis
- Optimasi systemd service ZiVPN
- Proteksi ZiVPN dari OOM Killer

---

## Support OS

Script ini cocok untuk:

- Debian 10 / 11 / 12
- Ubuntu 20.04 / 22.04 / 24.04

Disarankan menjalankan script ini sebagai `root`.

---

## Port Yang Dilindungi

Script ini tidak akan mengganggu port ZiVPN berikut:

```bash
UDP : 5667
UDP : 7300
UDP : 6000-19999
TCP : 5888
TCP : 22
```

Keterangan:

- `5667/udp` = ZiVPN UDP Server
- `5888/tcp` = ZiVPN REST API
- `7300/udp` = UDPGW
- `6000-19999/udp` = NAT UDP Range
- `22/tcp` = SSH VPS

---

# Cara Install

Gunakan salah satu metode install di bawah ini.

---

## 1. Perintah Full Install

Perintah ini cocok untuk VPS baru, karena akan install dependensi dasar terlebih dahulu.

```bash
apt update -y && apt install -y curl wget git && wget -O optimize-vps-zivpn.sh https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh && chmod +x optimize-vps-zivpn.sh && sudo bash optimize-vps-zivpn.sh
```

---

## 2. Install Jika Sudah Login Sebagai Root

Gunakan ini jika kamu sudah masuk VPS sebagai user `root`.

```bash
wget -O optimize-vps-zivpn.sh https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh && chmod +x optimize-vps-zivpn.sh && bash optimize-vps-zivpn.sh
```

---

## 3. Install Sekali Jalan via curl

Gunakan ini jika VPS sudah tersedia `curl`.

```bash
curl -fsSL https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh -o optimize-vps-zivpn.sh && chmod +x optimize-vps-zivpn.sh && sudo bash optimize-vps-zivpn.sh
```

---

## 4. Install via wget

Gunakan ini jika VPS sudah tersedia `wget`.

```bash
wget -O optimize-vps-zivpn.sh https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh && chmod +x optimize-vps-zivpn.sh && sudo bash optimize-vps-zivpn.sh
```

---

## 5. Install via Git Clone

Gunakan ini jika ingin clone repository GitHub terlebih dahulu.

```bash
apt update -y && apt install -y git
git clone https://github.com/ziflazz-sketch/Optimal.git
cd Optimal
chmod +x optimize-vps-zivpn.sh
sudo bash optimize-vps-zivpn.sh
```

Jika sudah login sebagai root:

```bash
apt update -y && apt install -y git
git clone https://github.com/ziflazz-sketch/Optimal.git
cd Optimal
chmod +x optimize-vps-zivpn.sh
bash optimize-vps-zivpn.sh
```

---

## 6. Install Langsung Tanpa Simpan File

Perintah ini langsung menjalankan script dari GitHub.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh)
```

---

## 7. Update / Jalankan Ulang Script Terbaru

Gunakan ini jika ingin mengambil ulang script terbaru dari GitHub.

```bash
rm -f optimize-vps-zivpn.sh
wget -O optimize-vps-zivpn.sh https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh
chmod +x optimize-vps-zivpn.sh
sudo bash optimize-vps-zivpn.sh
```

Jika sudah login sebagai root:

```bash
rm -f optimize-vps-zivpn.sh
wget -O optimize-vps-zivpn.sh https://raw.githubusercontent.com/ziflazz-sketch/Optimal/main/optimize-vps-zivpn.sh
chmod +x optimize-vps-zivpn.sh
bash optimize-vps-zivpn.sh
```

---

# Setelah Install

Disarankan reboot VPS setelah optimasi selesai:

```bash
reboot
```

Setelah VPS hidup kembali, cek status service:

```bash
systemctl status zivpn.service
systemctl status zivpn-api.service
systemctl status badvpn-udpgw.service
```

Cek performa VPS:

```bash
htop
```

Cek port aktif:

```bash
ss -tulpn
```

Cek cron optimizer:

```bash
crontab -l
```

---

# Log Monitoring

CPU Guard:

```bash
tail -f /var/log/zivpn-cpu-guard.log
```

Watchdog ZiVPN:

```bash
tail -f /var/log/zivpn-watchdog.log
```

Cleanup otomatis:

```bash
tail -f /var/log/zivpn-cleanup.log
```

---

# Cron Otomatis

Script akan membuat cron otomatis:

```bash
* * * * * /usr/local/bin/zivpn-cpu-guard.sh
*/2 * * * * /usr/local/bin/zivpn-watchdog.sh
0 3 * * * /usr/local/bin/zivpn-cleanup.sh
```

Keterangan:

- CPU Guard berjalan setiap 1 menit
- Watchdog berjalan setiap 2 menit
- Cleanup berjalan setiap hari jam 03:00

---

# File Yang Dibuat

Script akan membuat beberapa file berikut:

```bash
/etc/sysctl.d/99-zivpn-optimize.conf
/etc/security/limits.d/99-zivpn.conf
/usr/local/bin/zivpn-cpu-guard.sh
/usr/local/bin/zivpn-watchdog.sh
/usr/local/bin/zivpn-cleanup.sh
/etc/systemd/system/zivpn.service.d/optimize.conf
```

---

# Catatan Penting

Script ini membutuhkan akses root.

Jalankan dengan:

```bash
sudo bash optimize-vps-zivpn.sh
```

Atau jika sudah login sebagai root:

```bash
bash optimize-vps-zivpn.sh
```

Pastikan server ZiVPN sudah terinstall sebelum menjalankan script ini agar optimasi service ZiVPN bisa diterapkan dengan benar.

---

# Credit

Created for ZiVPN UDP Server optimization.

By **ZIFLAZZ**
