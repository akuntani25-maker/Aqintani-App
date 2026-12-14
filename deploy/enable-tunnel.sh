#!/usr/bin/env bash
# Pindahkan VPS ke mode Cloudflare Tunnel (dibutuhkan untuk server cadangan di PC toko).
#   sudo /opt/aqintani/deploy/enable-tunnel.sh        -> aktifkan (minta token tunnel)
#   sudo /opt/aqintani/deploy/enable-tunnel.sh off    -> kembali ke mode lama (HTTPS langsung di VPS)
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
cd "$(dirname "$(readlink -f "$0")")"
[ -f .env ] || { echo "File .env tidak ada. Jalankan install.sh dulu."; exit 1; }

set_env() {  # set_env KUNCI NILAI  (mengganti baris lama bila ada)
  grep -v "^$1=" .env > .env.tmp || true
  printf '%s=%s\n' "$1" "$2" >> .env.tmp
  mv .env.tmp .env
}
get_env() { grep "^$1=" .env | tail -1 | cut -d= -f2- || true; }

if [ "${1:-}" = "off" ]; then
  old="$(get_env DIRECT_SITE_ADDRESS)"
  [ -n "$old" ] || { echo "Mode lama tidak tercatat; isi SITE_ADDRESS di .env secara manual."; exit 1; }
  docker compose stop tunnel 2>/dev/null || true
  set_env SITE_ADDRESS "$old"
  set_env HTTP_BIND 0.0.0.0
  set_env COMPOSE_PROFILES ""
  chmod 600 .env
  docker compose up -d
  echo "Kembali ke mode HTTPS langsung ($old). Pastikan DNS domain menunjuk ke IP VPS."
  exit 0
fi

echo "=== Aktifkan Cloudflare Tunnel di VPS ==="
read -r -s -p "Tempel token tunnel dari Cloudflare (tulisan tidak tampil, itu normal): " TOKEN </dev/tty; echo
TOKEN="$(printf '%s' "$TOKEN" | tr -d '[:space:]')"
# token kadang ikut tersalin bersama perintah "cloudflared ... install <token>"
TOKEN="${TOKEN##*install}"; TOKEN="${TOKEN##*--token}"
[ "${#TOKEN}" -ge 80 ] || { echo "Token terlalu pendek. Salin token lengkap dari halaman tunnel Cloudflare."; exit 1; }

cur="$(get_env CORS_ORIGINS)"; def="https://toko.aqintani.online"
case "$cur" in https://*) def="${cur%%,*}";; esac
read -r -p "Alamat aplikasi [$def]: " URL </dev/tty; URL="${URL:-$def}"; URL="${URL%/}"
case "$URL" in https://*) ;; *) echo "Alamat harus diawali https://"; exit 1;; esac

site="$(get_env SITE_ADDRESS)"
[ "$site" != ":80" ] && [ -z "$(get_env DIRECT_SITE_ADDRESS)" ] && set_env DIRECT_SITE_ADDRESS "$site"
set_env TUNNEL_TOKEN "$TOKEN"
set_env PUBLIC_URL "$URL"
set_env CORS_ORIGINS "$URL"
set_env NODE_NAME vps
set_env SITE_ADDRESS ":80"
set_env HTTP_BIND 127.0.0.1        # aplikasi hanya bisa diakses lewat Cloudflare
set_env COMPOSE_PROFILES tunnel
chmod 600 .env

docker compose up -d --build </dev/null
echo "Menunggu sambungan Cloudflare..."
for _ in $(seq 1 40); do
  if curl -fsS -m 8 "$URL/api/node" 2>/dev/null | grep -q '"vps"'; then
    echo "BERHASIL: $URL dilayani VPS lewat Cloudflare Tunnel."
    echo "Port 80 dan 443 di firewall Biznet Gio boleh ditutup (cukup port 22 untuk SSH)."
    exit 0
  fi
  sleep 5
done
echo "Belum tersambung. Periksa: (1) public hostname tunnel menunjuk ke http://web:80,"
echo "(2) DNS domain sudah di Cloudflare. Log: cd $(pwd) && docker compose logs --tail 50 tunnel"
exit 1
