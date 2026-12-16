#!/usr/bin/env bash
# Backup database + foto produk ke /opt/aqintani/deploy/backups (disimpan 14 hari).
# Untuk memulihkan: sudo /opt/aqintani/deploy/restore.sh <file-db.archive.gz>
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
set -a; . ./.env; set +a
TS="$(date +%Y%m%d-%H%M)"
mkdir -p backups
DB="backups/db-$TS.archive.gz"; FOTO="backups/foto-$TS.tgz"

# tulis ke .part dulu: bila gagal di tengah jalan, tidak ada file backup rusak yang tertinggal
trap 'rm -f "$DB.part" "$FOTO.part"' EXIT
docker compose exec -T mongo mongodump --db "${DB_NAME:-aqintani}" --archive --gzip > "$DB.part"
gzip -t "$DB.part"
mv "$DB.part" "$DB"
docker run --rm -v aqintani_uploads:/u:ro -v "$PWD/backups":/b alpine tar czf "/b/foto-$TS.tgz.part" -C /u .
gzip -t "$FOTO.part"
mv "$FOTO.part" "$FOTO"

# hapus backup lebih dari 14 hari
find backups -maxdepth 1 -type f \( -name 'db-*.archive.gz' -o -name 'foto-*.tgz' \) -mtime +14 -delete

SIZE="$(du -sh "$DB" | cut -f1)"
echo "$(date '+%F %T') backup selesai: $(basename "$DB") ($SIZE), $(basename "$FOTO")"
