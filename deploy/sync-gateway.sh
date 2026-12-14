#!/usr/bin/env bash
# Pintu untuk PC cadangan di toko. Dipanggil lewat SSH sebagai user "aqsync", yang hanya boleh
# menjalankan skrip ini (diatur oleh setup-standby.sh). Satu perintah per sambungan.
#   status         keadaan VPS (versi aplikasi, tunnel)
#   env            pengaturan yang harus sama di PC (kunci rahasia, nama database, token tunnel)
#   export-db      salinan database (arsip mongodump gzip) ke stdout
#   export-photos  foto produk (tar.gz) ke stdout
#   stop-tunnel    putus sambungan Cloudflare VPS (saat PC diaktifkan)
#   import-db      terima database dari PC (stdin) dan ganti isi database VPS
#   import-photos  terima foto produk dari PC (stdin)
#   start          nyalakan lagi semua layanan VPS (tunnel ikut menyambung)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
set -a; . ./.env; set +a
DB="${DB_NAME:-aqintani}"
ACTION="${1:-}"
mkdir -p backups/dari-pc
log() { echo "$(date '+%F %T') $*" >> backups/sync-gateway.log; }
log "perintah: ${ACTION:-<kosong>}"

receive() {  # simpan stdin ke file; tolak bila kosong
  local f="$1"
  cat > "$f"
  [ -s "$f" ] || { echo "Data kosong diterima, dibatalkan." >&2; rm -f "$f"; exit 3; }
}

case "$ACTION" in
  status)
    t=stopped; docker compose ps --status running --services 2>/dev/null | grep -qx tunnel && t=running
    printf '{"node":"vps","commit":"%s","tunnel":"%s","time":"%s"}\n' \
      "$(git -C .. rev-parse HEAD 2>/dev/null)" "$t" "$(date -Is)" ;;
  env)
    for k in SECRET_KEY DB_NAME CORS_ORIGINS MONGO_IMAGE PUBLIC_URL TUNNEL_TOKEN; do
      printf '%s=%s\n' "$k" "${!k:-}"
    done ;;
  export-db)
    docker compose exec -T mongo mongodump --quiet --db "$DB" --archive --gzip ;;
  export-photos)
    docker run --rm -v aqintani_uploads:/u:ro alpine:3.20 tar czf - -C /u . ;;
  stop-tunnel)
    docker compose stop tunnel >&2 || true
    echo ok ;;
  import-db)
    f="backups/dari-pc/db-$(date +%Y%m%d-%H%M%S).archive.gz"
    receive "$f"
    docker compose stop tunnel backend >&2 || true      # jangan ada transaksi selama mengganti data
    ./backup.sh >&2 || log "peringatan: backup sebelum impor gagal"
    docker compose exec -T mongo mongorestore --quiet --drop --gzip --archive --nsInclude "$DB.*" < "$f"
    log "database dari PC dipulihkan: $f"
    echo ok ;;
  import-photos)
    f="backups/dari-pc/foto-$(date +%Y%m%d-%H%M%S).tgz"
    receive "$f"
    docker run --rm -v aqintani_uploads:/u -v "$PWD/backups/dari-pc":/b:ro alpine:3.20 tar xzf "/b/$(basename "$f")" -C /u
    echo ok ;;
  start)
    docker compose up -d </dev/null >&2
    echo ok ;;
  *)
    echo "Perintah tidak dikenal: $ACTION" >&2; exit 2 ;;
esac
