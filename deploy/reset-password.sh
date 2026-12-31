#!/usr/bin/env bash
# Ganti password akun aplikasi langsung dari server (bila tidak bisa login).
#   sudo /opt/aqintani/deploy/reset-password.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
cd "$(dirname "$(readlink -f "$0")")"
docker compose cp reset_password.py backend:/tmp/reset_password.py >/dev/null
docker compose exec -it backend python /tmp/reset_password.py </dev/tty
docker compose restart backend >/dev/null   # sekaligus membuka kunci batas percobaan login
echo "Server dimuat ulang."
