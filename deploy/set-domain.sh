#!/usr/bin/env bash
# Pasang atau ganti domain aplikasi, dengan HTTPS otomatis.
#   sudo /opt/aqintani/deploy/set-domain.sh            (ditanya nama domainnya)
#   sudo /opt/aqintani/deploy/set-domain.sh aqintani.tech
# Sebelumnya, buat DNS record tipe A untuk domain itu yang menunjuk ke IP VPS ini.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
cd "$(dirname "$(readlink -f "$0")")"
[ -f .env ] || { echo "File .env tidak ada. Jalankan install.sh dulu."; exit 1; }

set_env() { grep -v "^$1=" .env > .env.tmp || true; printf '%s=%s\n' "$1" "$2" >> .env.tmp; mv .env.tmp .env; }
get_env() { grep "^$1=" .env | tail -1 | cut -d= -f2- || true; }

if [ "$(get_env COMPOSE_PROFILES)" = "tunnel" ]; then
  echo "VPS ini memakai Cloudflare Tunnel. Ganti domain lewat dashboard Cloudflare dan enable-tunnel.sh."
  exit 1
fi

DOMAIN="${1:-}"
[ -n "$DOMAIN" ] || read -r -p "Nama domain (contoh: aqintani.tech): " DOMAIN </dev/tty
DOMAIN="$(printf '%s' "$DOMAIN" | tr 'A-Z' 'a-z' | sed -e 's#^https\?://##' -e 's#/.*$##' -e 's/[[:space:]]//g')"
if ! printf '%s' "$DOMAIN" | grep -Eq '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}$'; then
  echo "Nama domain tidak valid: '$DOMAIN'"; exit 1
fi

# DNS harus sudah menunjuk ke VPS ini, kalau tidak sertifikat HTTPS gagal dibuat
MYIP="$(curl -fsS -4 -m 10 https://api.ipify.org 2>/dev/null || curl -fsS -4 -m 10 https://ifconfig.me 2>/dev/null || true)"
DNSIP="$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk '{print $1; exit}' || true)"
echo "IP VPS ini        : ${MYIP:-tidak diketahui}"
echo "DNS $DOMAIN : ${DNSIP:-belum ada}"
if [ -z "$DNSIP" ] || { [ -n "$MYIP" ] && [ "$DNSIP" != "$MYIP" ]; }; then
  echo
  echo "PERINGATAN: DNS $DOMAIN belum menunjuk ke VPS ini."
  echo "Buat DNS record tipe A: nama '@' (atau subdomain), isi ${MYIP:-IP VPS ini}, lalu tunggu 5-30 menit."
  read -r -p "Tetap lanjutkan? (y/T): " yn </dev/tty
  [ "$yn" = "y" ] || { echo "Dibatalkan. Jalankan lagi setelah DNS aktif."; exit 1; }
fi

old="$(get_env SITE_ADDRESS)"
set_env SITE_ADDRESS "$DOMAIN"
set_env CORS_ORIGINS "https://$DOMAIN"
set_env PUBLIC_URL "https://$DOMAIN"
chmod 600 .env
echo "Mengganti alamat aplikasi: ${old:-(kosong)} -> $DOMAIN"
docker compose up -d </dev/null

echo "Menunggu sertifikat HTTPS (bisa 1-2 menit)..."
for _ in $(seq 1 30); do
  if curl -fsS -m 8 "https://$DOMAIN/api/health" 2>/dev/null | grep -q ok; then
    echo
    echo "BERHASIL. Aplikasi sekarang di: https://$DOMAIN"
    exit 0
  fi
  sleep 5
done
echo
echo "HTTPS belum aktif. Periksa: (1) DNS sudah menunjuk ke IP VPS, (2) port 80 dan 443 terbuka di firewall VPS."
echo "Log: cd $(pwd) && docker compose logs --tail 50 web"
exit 1
