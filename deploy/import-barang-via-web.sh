#!/usr/bin/env bash
# Ambil DATA BARANG SAJA dari aplikasi lama (Emergent) lewat web-nya.
#   sudo /opt/aqintani/deploy/import-barang-via-web.sh
# Mengganti kategori, gudang, supplier, barang (dan stok) di VPS ini. Transaksi, hutang-piutang
# dan akun pengguna tidak diubah. Backup VPS dibuat dulu.
set -euo pipefail
cd "$(dirname "$0")"

read -r -p "Data barang di VPS ini akan diganti data barang dari aplikasi lama. Ketik LANJUT: " ok </dev/tty
[ "$ok" = "LANJUT" ] || { echo "Dibatalkan."; exit 1; }

echo "Backup data VPS saat ini..."
./backup.sh || true

docker compose cp import_barang_from_web.py backend:/tmp/import_barang_from_web.py >/dev/null
docker compose exec -it backend python /tmp/import_barang_from_web.py </dev/tty
docker compose restart backend >/dev/null
echo "Server dimuat ulang. Silakan buka aplikasi dan login."
