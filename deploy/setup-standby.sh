#!/usr/bin/env bash
# Izinkan PC cadangan di toko mengambil salinan data dari VPS.
#   sudo /opt/aqintani/deploy/setup-standby.sh
# Membuat user "aqsync" yang HANYA bisa menjalankan sync-gateway.sh (tidak bisa login shell),
# lalu memasang kunci SSH milik PC toko (ditampilkan oleh SIAPKAN-PC di PC toko).
set -euo pipefail
[ "$(id -u)" -eq 0 ] || exec sudo "$0" "$@"
DIR="$(dirname "$(readlink -f "$0")")"
GW="$DIR/sync-gateway.sh"
chmod 755 "$GW"

id aqsync >/dev/null 2>&1 || useradd --create-home --shell /bin/sh aqsync
passwd -l aqsync >/dev/null 2>&1 || true          # tanpa password: hanya kunci SSH

echo "Tempel kunci PC toko (satu baris, diawali ssh-ed25519), lalu tekan Enter:"
read -r KEY </dev/tty
case "$KEY" in ssh-ed25519\ *|ssh-rsa\ *) ;; *) echo "Itu bukan kunci SSH. Dibatalkan."; exit 1;; esac

install -d -m 700 -o aqsync -g aqsync /home/aqsync/.ssh
# perintah dikunci: apa pun yang diminta PC, yang dijalankan hanya sync-gateway.sh <aksi>
printf 'command="sudo -n %s \\"$SSH_ORIGINAL_COMMAND\\"",no-pty,no-port-forwarding,no-agent-forwarding,no-X11-forwarding %s\n' \
  "$GW" "$KEY" > /home/aqsync/.ssh/authorized_keys
chown aqsync:aqsync /home/aqsync/.ssh/authorized_keys
chmod 600 /home/aqsync/.ssh/authorized_keys

echo "aqsync ALL=(root) NOPASSWD: $GW" > /etc/sudoers.d/aqintani-sync
chmod 440 /etc/sudoers.d/aqintani-sync
visudo -cf /etc/sudoers.d/aqintani-sync >/dev/null

echo
echo "Selesai. PC toko sekarang bisa mengambil salinan data dari VPS ini."
echo "Kembali ke PC toko dan tekan Enter di jendela SIAPKAN-PC."
