#!/bin/sh
# Menjalankan Cloudflare Tunnel untuk server ini.
#
# Server utama (VPS) memakai YIELD_TO=pc: sebelum menyambung, dan setiap 20 detik selama
# tersambung, ia memeriksa siapa yang sedang melayani alamat aplikasi. Bila server cadangan
# (PC toko) sedang aktif, VPS tidak menyambung / memutus sambungannya sendiri, sehingga
# transaksi tidak pernah tercatat di dua server sekaligus.
# Server cadangan (PC) memakai YIELD_TO kosong: langsung menyambung saat diaktifkan.
set -u
NODE_NAME="${NODE_NAME:-vps}"
YIELD_TO="${YIELD_TO:-}"
PUBLIC_URL="${PUBLIC_URL%/}"
CHECK_EVERY="${CHECK_EVERY:-20}"
WAIT_EVERY="${WAIT_EVERY:-30}"
pid=""

log() { echo "$(date '+%F %T') [$NODE_NAME] $*"; }
stop_child() { [ -n "$pid" ] && kill "$pid" 2>/dev/null && wait "$pid" 2>/dev/null; pid=""; }
trap 'stop_child; exit 0' TERM INT

if [ -z "${TUNNEL_TOKEN:-}" ]; then
  log "TUNNEL_TOKEN kosong. Jalankan enable-tunnel.sh untuk mengisinya."
  sleep 3600; exit 1
fi

# true bila alamat aplikasi sedang dilayani server lain (YIELD_TO)
other_active() {
  [ -n "$YIELD_TO" ] && [ -n "$PUBLIC_URL" ] || return 1
  curl -fsS -m 8 -H 'Cache-Control: no-cache' "$PUBLIC_URL/api/node" 2>/dev/null \
    | grep -Eq "\"node\" *: *\"$YIELD_TO\""
}

while :; do
  if other_active; then
    log "server cadangan ($YIELD_TO) sedang aktif; server ini menunggu sampai dikembalikan."
    sleep "$WAIT_EVERY"
    continue
  fi
  log "menyambung ke Cloudflare"
  cloudflared tunnel --no-autoupdate run --token "$TUNNEL_TOKEN" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$CHECK_EVERY"
    # tiga kali periksa: bila dua server sempat tersambung, Cloudflare membagi permintaan
    if other_active || other_active || other_active; then
      log "server cadangan ($YIELD_TO) aktif terdeteksi; memutus sambungan server ini."
      stop_child
      break
    fi
  done
  pid=""
  sleep 5
done
