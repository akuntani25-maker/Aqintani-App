#!/usr/bin/env bash
# Backup harian + salin ke Google Drive. Dijalankan otomatis tiap malam (cron), dipasang oleh
# setup-gdrive-backup.sh. Bisa juga dijalankan manual: sudo /opt/aqintani/deploy/backup-gdrive.sh
#
# Di Google Drive (folder AqinTani-Backup):
#   harian/   backup tiap hari, disimpan 30 hari
#   bulanan/  backup tanggal 1 tiap bulan, disimpan 400 hari
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")" || exit 1
set -a; . ./.env; set +a
REMOTE="${GDRIVE_REMOTE:-gdrive}:${GDRIVE_FOLDER:-AqinTani-Backup}"
STATUS=backups/gdrive-status.txt
RC=(rclone --config /root/.config/rclone/rclone.conf --retries 5 --low-level-retries 10 --drive-use-trash=false)

log()  { echo "$(date '+%F %T') $*"; }
fail() { log "GAGAL: $*"; echo "GAGAL $(date '+%F %T') $*" > "$STATUS"; exit 1; }

command -v rclone >/dev/null || fail "rclone belum terpasang. Jalankan setup-gdrive-backup.sh"

# 1. backup lokal (database + foto)
./backup.sh || fail "backup lokal gagal"
DB="$(ls -1t backups/db-*.archive.gz 2>/dev/null | head -1)"
FOTO="$(ls -1t backups/foto-*.tgz 2>/dev/null | head -1)"
[ -n "$DB" ] && [ -n "$FOTO" ] || fail "file backup tidak ditemukan"
gzip -t "$DB" && gzip -t "$FOTO" || fail "file backup rusak"

# 2. unggah ke Google Drive (rclone memeriksa checksum setiap file)
"${RC[@]}" copy "$DB" "$REMOTE/harian/" || fail "unggah database ke Google Drive gagal"
"${RC[@]}" copy "$FOTO" "$REMOTE/harian/" || fail "unggah foto ke Google Drive gagal"
if [ "$(date +%d)" = "01" ]; then
  "${RC[@]}" copy "$DB" "$REMOTE/bulanan/" || fail "unggah backup bulanan gagal"
  "${RC[@]}" copy "$FOTO" "$REMOTE/bulanan/" || fail "unggah foto bulanan gagal"
fi

# 3. pastikan file benar-benar ada di Drive dengan ukuran yang sama
for f in "$DB" "$FOTO"; do
  want="$(stat -c %s "$f")"
  got="$("${RC[@]}" lsf --format s "$REMOTE/harian/$(basename "$f")" 2>/dev/null | head -1)"
  [ "$got" = "$want" ] || fail "verifikasi $(basename "$f") di Drive gagal (lokal $want, Drive ${got:-tidak ada})"
done

# 4. hapus backup lama di Drive (hanya file yang dibuat oleh backup ini)
"${RC[@]}" delete "$REMOTE/harian/" --min-age 30d --include 'db-*.archive.gz' --include 'foto-*.tgz' || log "peringatan: pembersihan harian gagal"
if "${RC[@]}" lsf "$REMOTE/bulanan/" >/dev/null 2>&1; then   # folder bulanan baru ada sejak tanggal 1 pertama
  "${RC[@]}" delete "$REMOTE/bulanan/" --min-age 400d --include 'db-*.archive.gz' --include 'foto-*.tgz' || log "peringatan: pembersihan bulanan gagal"
fi

echo "OK $(date '+%F %T') $(basename "$DB") $(basename "$FOTO")" > "$STATUS"
log "Google Drive: $(basename "$DB") dan $(basename "$FOTO") tersimpan di ${GDRIVE_FOLDER:-AqinTani-Backup}/harian"
