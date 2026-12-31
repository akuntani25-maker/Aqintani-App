# Panduan memasang Aqin Tani di VPS (Biznet Gio)

Aplikasi berjalan sepenuhnya di VPS Anda: database, server, dan tampilan. Tidak ada biaya
tambahan selain VPS yang sudah Anda bayar. Web lama di Emergent **tidak disentuh**; matikan
langganan Emergent hanya setelah versi VPS sudah Anda pakai dan cocok.

Kebutuhan: VPS Ubuntu 22.04/24.04, RAM minimal 2 GB (spesifikasi Anda: 2 GB RAM, 1 vCPU, 60 GB, Ubuntu 24.04 — cukup).

---

## Langkah 1 — Buka port 80 dan 443 di panel Biznet Gio

Di panel Biznet Gio, buka pengaturan firewall/security group VPS, lalu pastikan port berikut
boleh diakses dari mana saja: **22** (SSH), **80** (HTTP), **443** (HTTPS).

## Langkah 2 — (Disarankan) siapkan subdomain

Supaya web lama tetap jalan selama masa coba, pakai subdomain baru, misalnya
`toko.aqintani.online`. Di tempat Anda membeli domain, tambahkan DNS record:

| Tipe | Nama | Nilai |
| --- | --- | --- |
| A | toko | *IP publik VPS Anda* |

Tunggu 5–30 menit sampai aktif. Tanpa domain pun aplikasi bisa dicoba lewat `http://IP-VPS`,
tetapi tanpa HTTPS (password terkirim tanpa enkripsi), jadi pakai cara itu hanya untuk mencoba.

## Langkah 3 — Pasang aplikasi (satu perintah)

Masuk ke VPS lewat SSH (atau konsol web Biznet Gio), lalu jalankan:

```bash
curl -fsSL https://raw.githubusercontent.com/akuntani25-maker/Aqintani-App/aqintani-vps/deploy/install.sh | sudo bash
```

Anda akan ditanya:
- **Domain**: ketik subdomain dari langkah 2, atau kosongkan.
- **Email admin pertama**: tekan Enter untuk `admin@aqintani.com`.

Proses pertama ±5–10 menit. Di akhir akan tampil alamat aplikasi dan **password admin
pertama — catat**. HTTPS dipasang otomatis bila memakai domain.

## Langkah 4 — Pindahkan data dari Emergent

```bash
sudo /opt/aqintani/deploy/migrate-from-emergent.sh
```

- Tempel `MONGO_URL` dari pengaturan Emergent saat diminta (tulisan tidak tampil, itu normal).
- Ketik `PINDAHKAN` untuk konfirmasi.
- Semua data pindah: barang, stok, transaksi, pesanan kios, hutang, piutang, log, **akun dan
  password karyawan**. Foto produk diunduh dari web lama.
- Data di Emergent hanya dibaca, tidak diubah.
- Setelah selesai, login dengan akun lama Anda. Akun admin pertama dari langkah 3 tidak dipakai
  lagi karena tergantikan data lama.

**Bila database Emergent tidak bisa diakses dari luar** (pesan "Server selection timed out" atau
alamat `localhost` — database Atlas milik Emergent memang menolak koneksi dari luar), pakai
cara kedua: data diambil lewat web lama dengan login admin.

```bash
sudo git -C /opt/aqintani pull
sudo /opt/aqintani/deploy/migrate-via-web.sh
```

- Ketik `PINDAHKAN`, lalu isi alamat web lama (Enter untuk `https://aqintani.online`),
  email dan password **admin aplikasi lama**.
- Password akun tidak bisa diambil lewat web. Akun admin yang Anda pakai tetap memakai password
  lamanya; akun karyawan lain diberi **satu password sementara** yang ditampilkan di akhir.
  Minta tiap karyawan login lalu menggantinya di menu Profil.
- Tidak ikut pindah karena tidak tersedia lewat web lama: catatan biaya beli-luar kanvaser dan
  log retur/tukar kasir. Semua data lain (barang, stok, transaksi, pesanan, hutang, piutang,
  log aktivitas, foto) ikut pindah.
- Prosesnya beberapa menit (ratusan permintaan ke web lama); aplikasi lama hanya dibaca.

Skrip ini boleh dijalankan ulang (misalnya sesaat sebelum pindah total) untuk mengambil data terbaru.

## Langkah 5 — Ganti password (penting)

Repo GitHub aplikasi ini **publik**, dan beberapa file lama di dalamnya mencantumkan password
akun (`admin123`, `kasir123`, `123456`). Setelah data pindah, ganti password semua akun:
masing-masing login lalu buka menu **Profil → Ubah Password**.

## Langkah 6 — Pindah total dari Emergent

Setelah beberapa hari dipakai dan cocok:
1. Jalankan lagi langkah 4 untuk mengambil data terakhir dari Emergent.
2. Ubah DNS domain utama (`aqintani.online`) agar menunjuk ke IP VPS, lalu jalankan
   `sudo nano /opt/aqintani/deploy/.env`, ganti `SITE_ADDRESS` dan `CORS_ORIGINS` ke domain
   utama, simpan, dan jalankan `sudo /opt/aqintani/deploy/update.sh`.
3. Hentikan langganan Emergent.

---

## Backup otomatis ke Google Drive

Backup harian juga disalin ke Google Drive, jadi data tetap aman walaupun VPS hilang total.

**Memasang (sekali saja).** Masuk ke VPS dengan perintah khusus ini (bukan ssh biasa):

```
ssh -L 53682:127.0.0.1:53682 root@IP-VPS
/opt/aqintani/deploy/update.sh
/opt/aqintani/deploy/setup-gdrive-backup.sh
```

Saat muncul alamat `http://127.0.0.1:53682/auth?...`, salin ke browser komputer Anda, login dengan
akun Google tempat backup disimpan, lalu klik **Izinkan**. Backup hanya mendapat akses ke file yang
dibuatnya sendiri; file lain di Drive Anda tidak bisa dilihat atau diubah.

**Membuat aplikasi Google sendiri (wajib, sekali saja).** Aplikasi Google bawaan rclone sering penuh
dan sedang dihentikan Google, jadi backup memakai aplikasi Google milik Anda sendiri (gratis):

1. Buka **console.cloud.google.com**, login dengan akun Google tempat backup disimpan, buat
   **project baru** (mis. `aqintani-backup-2026`).
2. **APIs & Services → Library** → cari **Google Drive API** → **Enable**.
3. Buka **Google Auth Platform** (menu "OAuth consent screen") → **Get started**: nama aplikasi
   `Aqin Tani Backup`, email dukungan = email Anda, **Audience: External**, isi email kontak, setujui.
4. **Data access → Add or remove scopes** → di "Manually add scopes" tempel
   `https://www.googleapis.com/auth/drive.file` → **Add to table → Update → Save**.
5. **Audience → Publish app → Confirm** (status menjadi *In production*). Jangan dibiarkan *Testing*:
   pada mode Testing izin login berakhir setelah 7 hari dan backup otomatis akan gagal.
6. **Clients → Create client** → jenis **Desktop app** → nama bebas → **Create**. Catat **Client ID**
   dan **Client secret** (rahasia, jangan dibagikan). Keduanya ditanyakan oleh `setup-gdrive-backup.sh`.

**Jadwal & penyimpanan.** Tiap malam jam 02:30 (waktu server):
- `AqinTani-Backup/harian` di Google Drive: backup 30 hari terakhir;
- `AqinTani-Backup/bulanan`: backup tanggal 1 tiap bulan, disimpan 400 hari;
- di VPS sendiri: 14 hari terakhir.

Setiap file berisi data penjualan, hutang-piutang, dan akun karyawan. Pastikan akun Google itu
memakai verifikasi 2 langkah.

**Memeriksa.** Buka folder `AqinTani-Backup/harian` di Google Drive (harus ada file bertanggal hari
ini atau kemarin), atau di VPS: `tail -n 20 /var/log/aqintani-backup.log` dan
`cat /opt/aqintani/deploy/backups/gdrive-status.txt` (OK atau GAGAL beserta alasannya).
Backup manual kapan saja: `sudo /opt/aqintani/deploy/backup-gdrive.sh`.

**Memulihkan dari Google Drive** (misalnya ke VPS baru, setelah `install.sh`):
1. Unduh dari folder `AqinTani-Backup/harian` file `db-TANGGAL.archive.gz` dan `foto-TANGGAL.tgz`
   dengan tanggal yang sama.
2. Kirim ke VPS dari PowerShell di komputer Anda (dari folder tempat file diunduh):
   ```
   scp db-TANGGAL.archive.gz foto-TANGGAL.tgz root@IP-VPS:/opt/aqintani/deploy/backups/
   ```
3. Di VPS:
   ```
   cd /opt/aqintani/deploy
   sudo ./restore.sh backups/db-TANGGAL.archive.gz backups/foto-TANGGAL.tgz
   ```

## Menggabungkan data dari server lain (tanpa menghapus data di sini)

Untuk memasukkan data dari backup server lain (mis. VPS Biznet) ke server ini, sementara data yang
sudah ada di sini tetap utuh:

```
sudo /opt/aqintani/deploy/merge-from-backup.sh backups/db-TANGGAL.archive.gz backups/foto-TANGGAL.tgz
```

- Barang, supplier, kategori, kios, kanvaser, kendaraan, petani, dan akun yang **sudah ada** di sini
  (nama/email sama) memakai data di sini: harga, stok, dan password tidak berubah. Kolom yang kosong
  di sini (mis. foto, barcode, telepon) diisi dari backup. Pengecualian: **supplier barang** memakai
  supplier dari backup (bila di backup ada suppliernya).
- Yang **belum ada** di sini ditambahkan, beserta stoknya.
- Semua riwayat dari backup (transaksi, pesanan, pembelian, pembayaran, log) ditambahkan.
- Sebelum mengubah apa pun, alat ini menampilkan laporan dan meminta Anda mengetik `GABUNG`.
  Server ini dibackup otomatis lebih dulu. Menjalankannya dua kali tidak menggandakan data.

## Server cadangan (bila VPS mati)

Agar aplikasi tetap jalan saat VPS mati, PC toko bisa dijadikan server cadangan dengan alamat yang
sama. Lihat **PANDUAN_SERVER_CADANGAN.md**.

## Pemakaian sehari-hari

| Keperluan | Perintah |
| --- | --- |
| Backup manual | `sudo /opt/aqintani/deploy/backup.sh` |
| Lihat daftar backup | `ls -lh /opt/aqintani/deploy/backups` |
| Pulihkan dari backup | `sudo /opt/aqintani/deploy/restore.sh backups/db-TANGGAL.archive.gz backups/foto-TANGGAL.tgz` |
| Perbarui aplikasi | `sudo /opt/aqintani/deploy/update.sh` |
| Cek status | `cd /opt/aqintani/deploy && sudo docker compose ps` |
| Lihat log server | `cd /opt/aqintani/deploy && sudo docker compose logs --tail 100 backend` |
| Restart semua | `cd /opt/aqintani/deploy && sudo docker compose restart` |

**Backup otomatis** berjalan setiap hari jam 02:30 (waktu server) dan disimpan 14 hari di
`/opt/aqintani/deploy/backups`. Backup itu ada di VPS yang sama, jadi **seminggu sekali unduh
salinannya ke komputer Anda** (misalnya dengan WinSCP atau FileZilla, folder di atas). Bila VPS
rusak total, salinan inilah yang menyelamatkan data.

**Pembaruan keamanan Ubuntu**: sebulan sekali jalankan
`sudo apt update && sudo apt upgrade -y && sudo reboot`. Aplikasi menyala lagi otomatis setelah reboot.

## Peta lokasi kios mitra

Peta memakai OpenStreetMap: gratis, tanpa kunci API, tanpa pengaturan.

- **Admin/kantor**: menu Kios Mitra → ikon edit → bagian "Lokasi pada Peta". Klik titik kios di
  peta (penanda bisa digeser), atau cari nama desa dulu, lalu Simpan. Tombol "Lihat Peta"
  menampilkan semua kios; warna penanda: hijau lunas, kuning ada piutang, oranye melewati limit.
- **Kanvaser di lapangan**: saat berada di kios, buka pesanan kios itu lalu tekan
  "Simpan lokasi kios di sini". Lokasi diambil dari GPS HP (izinkan akses lokasi di browser).
  Kanvaser hanya bisa mengubah lokasi, bukan data kios lainnya.
- "Petunjuk arah" / "Arah ke kios" membuka Google Maps di HP untuk navigasi.
- GPS hanya berfungsi lewat alamat **https://** (pakai domain, bukan `http://IP-VPS`).

## Keamanan

- **Hak akses per peran dijaga di server.** Kasir hanya bisa memakai fitur kasir. Kanvaser
  hanya bisa melihat dan mengubah pesanannya sendiri. Fitur lain ditolak walaupun alamatnya
  diketik langsung.
- **Tebak password diblokir.** Setelah 5 kali salah password untuk satu akun, login dari
  perangkat itu dikunci 15 menit.
- **Password minimal 8 karakter.** Setelah password diganti, semua HP/komputer yang masih
  login dengan password lama otomatis keluar.
- **Server cetak di komputer kasir** (`print_server.py`) sekarang hanya menerima perintah dari
  aplikasi Aqin Tani di komputer itu sendiri. Unduh ulang lewat tombol unduh di halaman struk,
  lalu jalankan versi baru. Bila memakai alamat selain `*.aqintani.online`, isi variabel
  lingkungan `AQINTANI_ORIGINS` dengan alamat itu.
- Impor Excel hanya menerima `.xlsx` atau `.csv`. File `.xls` lama perlu disimpan ulang
  sebagai `.xlsx`.

## Susunan teknis

- `deploy/docker-compose.yml`: tiga layanan — `mongo` (database, cache dibatasi 256 MB agar muat
  di RAM 2 GB), `backend` (FastAPI), `web` (Caddy: tampilan + HTTPS otomatis + meneruskan `/api`).
- Data tersimpan di volume Docker `aqintani_mongo-data` dan `aqintani_uploads` (foto produk).
- Pengaturan rahasia di `deploy/.env` (dibuat oleh install.sh, tidak masuk Git).
- CPU tanpa AVX otomatis memakai MongoDB 4.4.

## Bila ada masalah

- **Halaman tidak terbuka**: cek port 80/443 di panel Biznet Gio, lalu `sudo docker compose ps`.
- **HTTPS gagal**: pastikan DNS domain sudah menunjuk ke IP VPS (`ping toko.aqintani.online`),
  lalu `sudo docker compose restart web`.
- **Build kehabisan memori**: install.sh sudah menambah swap 2 GB; jalankan ulang install.sh.
