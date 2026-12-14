# Server cadangan Aqin Tani di PC toko

Bila VPS Biznet Gio mati, PC di toko mengambil alih alamat `https://toko.aqintani.online`
dengan satu klik. Karyawan dan kanvaser tetap memakai alamat yang sama. Biaya: **Rp0**
(Cloudflare gratis, Docker Desktop gratis untuk usaha kecil).

```
NORMAL                                    SAAT VPS MATI
Karyawan & kanvaser                       Karyawan & kanvaser
        | toko.aqintani.online                    | toko.aqintani.online
        v                                         v
   Cloudflare (gratis)                       Cloudflare (gratis)
        |                                         |
        v                                         v
   VPS Biznet  -- salinan data tiap 15 menit -->  PC toko (diaktifkan)
```

- PC toko menyimpan salinan database setiap 15 menit dan foto produk setiap jam.
  Bila VPS mati mendadak, paling banyak **15 menit transaksi terakhir** perlu dicatat ulang.
- **Hanya satu server yang melayani pada satu waktu.** Bila VPS menyala lagi saat PC sedang aktif,
  VPS otomatis menunggu dan tidak menerima transaksi sampai Anda menjalankan KEMBALIKAN-KE-VPS.
  Dengan begitu data uang dan stok tidak pernah terpecah dua.
- Kunci rahasia login sama di kedua server, jadi biasanya karyawan tidak perlu login ulang.

Pemasangan dilakukan **sekali**, sebaiknya saat toko tutup. Aplikasi akan terputus beberapa menit
pada langkah 5–7.

---

## Bagian A — Pindahkan pengelolaan domain ke Cloudflare (gratis)

1. Daftar di **cloudflare.com**, pilih **Add a domain**, isi `aqintani.online`, pilih paket **Free**.
2. Cloudflare memindai catatan DNS yang ada. Periksa daftarnya: harus ada `toko` (IP VPS),
   catatan untuk `aqintani.online`, dan catatan email (MX) bila domain dipakai untuk email.
   Tambahkan yang belum ada sebelum lanjut.
3. Cloudflare memberi **dua nameserver** (berakhiran `ns.cloudflare.com`). Catat keduanya.
4. Di **IONOS**: masuk akun → **Domains & SSL** → pilih `aqintani.online` → tab **Name Server** →
   **Use custom name servers** → isi Name Server 1 dan 2 dengan nameserver Cloudflare → **Save**.
   Bila DNSSEC aktif di IONOS, matikan dulu.
5. Tunggu sampai Cloudflare menyatakan domain **Active** (biasanya beberapa menit, paling lama
   24 jam; Cloudflare mengirim email).

## Bagian B — Buat Cloudflare Tunnel dan sambungkan VPS

6. Di dashboard Cloudflare: **Networking → Tunnels → Create Tunnel**, beri nama `aqintani`.
   Cloudflare menampilkan perintah pemasangan yang berisi **token** panjang. **Salin perintah itu**
   (jangan dijalankan di mana pun).
7. Masih di Cloudflare, menu **DNS → Records**: hapus catatan **A** bernama `toko`.
8. Buka tunnel `aqintani` → **Routes → Add route → Published application**:
   - Subdomain: `toko`, Domain: `aqintani.online`
   - Service URL: `http://web:80`
   - Simpan.
9. Masuk ke VPS lewat PowerShell (SSH) seperti biasa, lalu jalankan:
   ```
   sudo /opt/aqintani/deploy/update.sh
   sudo /opt/aqintani/deploy/enable-tunnel.sh
   ```
   Tempel perintah/token dari langkah 6 saat diminta (klik kanan), tekan Enter, lalu Enter lagi
   untuk alamat `https://toko.aqintani.online`. Harus muncul **BERHASIL**.
10. (Disarankan) di firewall Biznet Gio, tutup port 80 dan 443. Cukup port 22 (SSH) yang terbuka;
    aplikasi sekarang hanya bisa dicapai lewat Cloudflare.

Bila ingin kembali ke cara lama: `sudo /opt/aqintani/deploy/enable-tunnel.sh off`, lalu buat lagi
catatan A `toko` ke IP VPS.

## Bagian C — Siapkan PC toko

Syarat: Windows 10/11 64-bit, RAM minimal 8 GB, sisa disk ±20 GB, menyala selama jam toko.

11. Pasang **Docker Desktop** dari docker.com (pilih *Use WSL 2*), restart PC, buka Docker Desktop
    sekali. Di **Settings → General**, centang **Start Docker Desktop when you sign in**.
12. Buka **PowerShell** di PC toko, jalankan:
    ```
    irm https://raw.githubusercontent.com/akuntani25-maker/Aqintani-App/aqintani-vps/deploy/pc-cadangan/pasang.ps1 | iex
    ```
    Paket dipasang di `C:\AqintaniCadangan`, lalu jendela **SIAPKAN-PC** berjalan:
    - isi **alamat IP VPS**;
    - jendela menampilkan **kunci PC** (sudah otomatis tersalin). Buka PowerShell kedua, masuk ke VPS,
      jalankan `sudo /opt/aqintani/deploy/setup-standby.sh`, tempel kunci, Enter;
    - kembali ke jendela SIAPKAN-PC, tekan Enter;
    - tunggu build aplikasi (10–20 menit, sekali saja).
13. Di Desktop muncul tiga pintasan: **AKTIFKAN server cadangan**, **KEMBALIKAN ke VPS**, **STATUS**.
    Buka **STATUS**: semua baris harus hijau.

Keamanan: PC masuk ke VPS sebagai user khusus `aqsync` yang **hanya** bisa mengambil/mengirim salinan
data aplikasi. User itu tidak bisa login, tidak punya password, dan tidak bisa menjalankan perintah lain.

---

## Saat VPS mati

1. Klik dua kali **Aqin Tani - AKTIFKAN server cadangan** di Desktop PC toko.
2. Jendela menampilkan jam salinan data yang dipakai. Ketik `AKTIFKAN`, Enter.
3. Dalam 1–2 menit muncul **SERVER CADANGAN AKTIF**. Minta karyawan & kanvaser memuat ulang aplikasi.
4. Catat ulang transaksi yang terjadi setelah jam salinan (paling banyak 15 menit).

Bila internet toko juga mati: kasir tetap bisa memakai aplikasi di PC itu lewat `http://localhost`.
Komputer lain di Wi-Fi toko memakai `http://<alamat-IP-PC-toko>`.

## Saat VPS sudah pulih

Pilih waktu toko sepi, lalu klik dua kali **Aqin Tani - KEMBALIKAN ke VPS** dan ketik `KEMBALIKAN`.
Aplikasi berhenti sekitar 1–3 menit, semua data dari PC dikirim ke VPS (VPS membuat backup dulu),
lalu VPS melayani lagi dan PC kembali siaga. Bila pengiriman gagal di tengah jalan, data PC tetap
aman. Jalankan AKTIFKAN lagi untuk melanjutkan di PC, lalu coba KEMBALIKAN nanti.

## Bila VPS hilang total

PC tetap aktif selama VPS baru disiapkan. Lalu:

1. Pasang VPS baru dengan `install.sh` seperti dulu (tanpa memindahkan data).
2. Jalankan `enable-tunnel.sh` dengan **token tunnel yang sama** (Cloudflare → Networking → Tunnels
   → `aqintani`), lalu `setup-standby.sh` dengan kunci PC yang sama (isi file
   `C:\Users\<nama>\.ssh\aqintani_cadangan.pub`).
3. Di PC, buka `C:\AqintaniCadangan\deploy\.env` dengan Notepad, ganti `VPS_HOST` ke IP VPS baru.
4. Jalankan **KEMBALIKAN ke VPS**. Semua data dari PC pindah ke VPS baru.

## Latihan (disarankan sebulan sekali, saat toko tutup)

Jalankan **AKTIFKAN**, ketik `PAKSA` lalu `AKTIFKAN`, coba buka aplikasi, lalu jalankan
**KEMBALIKAN**. Saat VPS masih hidup, PC lebih dulu mengambil data paling baru dari VPS, jadi
latihan ini tidak menghilangkan transaksi.

## Perawatan

- PC toko harus menyala dan Docker Desktop berjalan agar salinan tetap baru. STATUS menampilkan
  umur salinan terakhir (kuning bila lebih dari 1 jam, merah bila lebih dari 1 hari).
- Bila VPS diperbarui (`update.sh`), PC ikut memperbarui dirinya otomatis pada malam hari
  (jam 20.00–07.00). Untuk memperbarui sekarang juga: jalankan `PERBARUI.bat` di
  `C:\AqintaniCadangan\deploy\pc-cadangan`.
- Catatan kejadian PC: `C:\AqintaniCadangan\deploy\backups\pc-cadangan.log`.
  Di VPS: `/opt/aqintani/deploy/backups/sync-gateway.log` dan
  `cd /opt/aqintani/deploy && sudo docker compose logs --tail 50 tunnel`.
- Paket PC diunduh dari repo GitHub. Bila repo dijadikan privat, pembaruan otomatis PC perlu
  disesuaikan dulu.
