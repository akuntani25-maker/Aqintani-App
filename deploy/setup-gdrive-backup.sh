#!/usr/bin/env bash
# Pasang backup harian otomatis ke Google Drive (sekali saja).
#
# PENTING: masuk ke VPS dengan perintah ini (bukan ssh biasa), supaya login Google bisa
# dibuka di browser komputer Anda:
#     ssh -L 53682:127.0.0.1:53682 root@IP-VPS
# lalu jalankan:
#     /opt/aqintani/deploy/setup-gdrive-backup.sh
#
# Akses yang diminta ke Google Drive hanya "file yang dibuat aplikasi ini" (drive.file):
# backup ini tidak bisa melihat atau mengubah file lain di Drive Anda.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
DIR="$(dirname "$(readlink -f "$0")")"
cd "$DIR"
[ -f .env ] || { echo "File .env tidak ada. Jalankan install.sh dulu."; exit 1; }
CONF=/root/.config/rclone/rclone.conf
REMOTE=gdrive
FOLDER="$(grep '^GDRIVE_FOLDER=' .env | tail -1 | cut -d= -f2- || true)"; FOLDER="${FOLDER:-AqinTani-Backup}"

echo "=== Backup otomatis ke Google Drive ==="

# 1. rclone (alat resmi untuk menyalin file ke Google Drive)
if ! command -v rclone >/dev/null; then
  echo "Memasang rclone..."
  # paket .deb resmi langsung dari rclone.org: tidak bergantung pada mirror apt penyedia VPS
  arch="$(dpkg --print-architecture 2>/dev/null || echo amd64)"
  deb="$(mktemp --suffix=.deb)"
  if { curl -fsSL -o "$deb" "https://downloads.rclone.org/rclone-current-linux-${arch}.deb" ||
       curl -fsSL -o "$deb" "https://github.com/rclone/rclone/releases/download/v1.69.3/rclone-v1.69.3-linux-${arch}.deb"; } &&
     dpkg -i "$deb" >/dev/null; then
    :
  else
    echo "Unduhan langsung gagal, mencoba lewat apt..."
    apt-get update -qq && apt-get install -y -qq unzip curl >/dev/null
    curl -fsSL https://rclone.org/install.sh | bash >/dev/null
  fi
  rm -f "$deb"
  command -v rclone >/dev/null || { echo "rclone gagal dipasang. Periksa koneksi internet VPS."; exit 1; }
fi
echo "rclone: $(rclone version | head -1)"

# 2. sambungkan ke Google Drive (login Google di browser komputer Anda)
if rclone --config "$CONF" listremotes 2>/dev/null | grep -qx "$REMOTE:"; then
  echo "Google Drive sudah tersambung sebelumnya."
else
  cat <<'TXT'

Sebentar lagi muncul alamat yang diawali  http://127.0.0.1:53682/auth
  1. Salin alamat itu (blok lalu klik kanan), buka di browser komputer Anda.
  2. Login dengan akun Google tempat backup akan disimpan, lalu klik Izinkan/Allow.
  3. Setelah browser menampilkan "Success!", kembali ke jendela ini.
Bila browser menampilkan "tidak dapat dijangkau", berarti Anda masuk ke VPS dengan ssh biasa:
tekan Ctrl+C, keluar (exit), lalu masuk lagi dengan:  ssh -L 53682:127.0.0.1:53682 root@IP-VPS

TXT
  read -r -p "Tekan Enter untuk mulai..." _ </dev/tty
  mkdir -p "$(dirname "$CONF")"
  rclone --config "$CONF" config create "$REMOTE" drive scope=drive.file </dev/tty
  chmod 600 "$CONF"
fi

# 3. uji tulis ke Drive
echo "Menguji Google Drive..."
probe="$(mktemp)"; echo "uji $(date -Is)" > "$probe"
rclone --config "$CONF" copyto "$probe" "$REMOTE:$FOLDER/.uji-sambungan.txt"
rclone --config "$CONF" deletefile "$REMOTE:$FOLDER/.uji-sambungan.txt" --drive-use-trash=false
rm -f "$probe"
echo "Google Drive: bisa ditulis. Folder backup: $FOLDER"

# 4. jadwal harian jam 02:30 (menggantikan backup lokal lama; backup lokal tetap dibuat)
chmod +x backup.sh backup-gdrive.sh
cat > /etc/cron.d/aqintani-backup <<EOF
# Backup harian Aqin Tani: lokal (14 hari) + Google Drive (30 hari, bulanan 400 hari)
30 2 * * * root $DIR/backup-gdrive.sh >> /var/log/aqintani-backup.log 2>&1
EOF
chmod 644 /etc/cron.d/aqintani-backup
cat > /etc/logrotate.d/aqintani-backup <<'EOF'
/var/log/aqintani-backup.log {
  monthly
  rotate 6
  compress
  missingok
  notifempty
}
EOF

# 5. backup pertama sekarang juga
echo "Membuat backup pertama dan mengunggahnya..."
if ./backup-gdrive.sh | tee -a /var/log/aqintani-backup.log; then
  echo
  echo "SELESAI. Backup otomatis berjalan tiap malam jam 02:30 (waktu server: $(date +%Z))."
  echo "Cek di Google Drive: folder $FOLDER/harian"
  echo "Catatan backup : tail -n 20 /var/log/aqintani-backup.log"
else
  echo "Backup pertama gagal. Lihat pesan di atas."
  exit 1
fi
