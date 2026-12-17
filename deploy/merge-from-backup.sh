#!/usr/bin/env bash
# Gabungkan data dari backup server lain (mis. VPS Biznet) ke server ini, TANPA menghapus data di sini.
#   sudo /opt/aqintani/deploy/merge-from-backup.sh backups/db-TANGGAL.archive.gz [backups/foto-TANGGAL.tgz]
# Langkah: muat backup ke database sementara -> tampilkan laporan -> backup server ini ->
#          konfirmasi GABUNG -> tambahkan data -> tambahkan foto yang belum ada -> hapus database sementara.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
cd "$(dirname "$(readlink -f "$0")")"
set -a; . ./.env; set +a
DB_FILE="${1:-}"; FOTO_FILE="${2:-}"
TMP_DB=merge_sumber
SRC_DB_NAME="${SRC_DB_NAME:-aqintani}"    # nama database di server sumber

[ -f "$DB_FILE" ] || { echo "Pakai: $0 backups/db-TANGGAL.archive.gz [backups/foto-TANGGAL.tgz]"; ls -1t backups 2>/dev/null | head; exit 1; }
gzip -t "$DB_FILE" || { echo "File $DB_FILE rusak atau belum lengkap terkirim."; exit 1; }
if [ -n "$FOTO_FILE" ]; then
  [ -f "$FOTO_FILE" ] && gzip -t "$FOTO_FILE" || { echo "File foto $FOTO_FILE tidak ada atau rusak."; exit 1; }
fi

drop_tmp() {
  docker compose exec -T backend python -c \
    "import os; from pymongo import MongoClient; MongoClient(os.environ['MONGO_URL']).drop_database('$TMP_DB')" >/dev/null 2>&1 || true
}
trap drop_tmp EXIT

echo "1/4 Memuat backup ke database sementara (data server ini belum disentuh)..."
drop_tmp
docker compose exec -T mongo mongorestore --quiet --gzip --archive \
  --nsInclude "$SRC_DB_NAME.*" --nsFrom "$SRC_DB_NAME.*" --nsTo "$TMP_DB.*" < "$DB_FILE"

echo "2/4 Backup data server ini dulu (untuk berjaga-jaga)..."
./backup.sh

echo "3/4 Laporan dan penggabungan..."
docker compose cp merge_from_backup.py backend:/tmp/merge_from_backup.py >/dev/null
if ! docker compose exec -it -e SRC_DB="$TMP_DB" -e SRC_LABEL="$(basename "$DB_FILE")" \
       backend python /tmp/merge_from_backup.py --apply </dev/tty; then
  echo "Penggabungan tidak dijalankan. Data server ini tidak berubah."
  exit 1
fi

if [ -n "$FOTO_FILE" ]; then
  echo "4/4 Menambahkan foto produk yang belum ada (foto yang sudah ada tidak ditimpa)..."
  docker run --rm -v aqintani_uploads:/u -v "$(readlink -f "$(dirname "$FOTO_FILE")")":/b:ro alpine:3.20 \
    sh -c "mkdir -p /t && tar xzf /b/$(basename "$FOTO_FILE") -C /t && cp -rn /t/. /u/"
else
  echo "4/4 (tanpa file foto)"
fi

docker compose restart backend >/dev/null
echo
echo "SELESAI. Buka aplikasi dan periksa data. Backup sebelum penggabungan ada di folder backups/."
