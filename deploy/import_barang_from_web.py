"""Ambil DATA BARANG SAJA dari aplikasi lama (Emergent) lewat web-nya, memakai login admin.

Dijalankan oleh import-barang-via-web.sh di dalam kontainer backend VPS.
Yang diambil : kategori, gudang, supplier (nama & kontak), barang (harga, satuan, isi per dus,
               barcode, foto) dan, bila dipilih, stok lama per gudang.
Yang TIDAK   : transaksi, pesanan kios, pembelian, hutang/piutang, pengguna, riwayat.
Aplikasi lama hanya DIBACA (GET); akun pengguna di VPS ini tidak diubah.
"""
import getpass
import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

import requests
from pymongo import MongoClient

TARGET = MongoClient(os.environ["MONGO_URL"])[os.environ.get("DB_NAME", "aqintani")]
UPLOAD_DIR = os.environ.get("UPLOAD_DIR", "/data/uploads")


def ask(prompt, default=""):
    v = input(f"{prompt}{f' [{default}]' if default else ''}: ").strip()
    return v or default


class Old:
    def __init__(self, base):
        self.base = base.rstrip("/")
        self.s = requests.Session()

    def login(self, email, password):
        try:
            r = self.s.post(f"{self.base}/api/auth/login", json={"email": email, "password": password}, timeout=60)
        except requests.RequestException as e:
            sys.exit(f"Tidak bisa menghubungi {self.base}: {e.__class__.__name__}. Aplikasi lama mungkin sudah tidak aktif.")
        if r.status_code != 200:
            sys.exit(f"Login ke aplikasi lama gagal ({r.status_code}). Periksa email/password.")
        data = r.json()
        self.s.headers["Authorization"] = f"Bearer {data['token']}"
        return data["user"]

    def get(self, path, **params):
        for attempt in range(4):
            try:
                r = self.s.get(f"{self.base}/api{path}", params=params, timeout=120)
                if r.status_code == 200:
                    return r.json()
                if r.status_code in (403, 404, 405, 422):
                    return None
            except requests.RequestException:
                pass
            time.sleep(2 * (attempt + 1))
        print(f"  ! gagal mengambil {path}")
        return None


def clean(docs):
    return [{k: v for k, v in d.items() if k != "_id"} for d in (docs or []) if isinstance(d, dict)]


def main():
    print("\n=== Ambil data barang dari aplikasi lama ===\n")
    base = ask("Alamat aplikasi lama", "https://aqintani.online")
    email = ask("Email admin aplikasi lama")
    password = getpass.getpass("Password admin aplikasi lama (tidak tampil): ")
    old = Old(base)
    if old.login(email, password).get("role") != "admin":
        sys.exit("Akun ini bukan admin. Pakai akun admin.")

    print("\nStok barang:")
    print("  1 = KOSONGKAN semua stok (0), lalu kantor mengisi stok terbaru di aplikasi  [disarankan]")
    print("  2 = pakai stok LAMA dari aplikasi lama (stok awal November, sudah tidak akurat)")
    mode = ask("Pilih 1 atau 2", "1")
    if mode not in ("1", "2"):
        sys.exit("Pilihan tidak dikenal. Dibatalkan.")

    print("\nMengambil data (aplikasi lama hanya dibaca)...")
    col = {
        "categories": clean(old.get("/categories")),
        "warehouses": clean(old.get("/warehouses")),
        "suppliers": clean(old.get("/suppliers")),
        "products": clean(old.get("/products")),
    }
    if not col["products"]:
        sys.exit("Daftar barang kosong atau gagal diambil. Tidak ada yang diubah di VPS.")

    now = datetime.now(timezone.utc).isoformat()
    if mode == "1":
        for p in col["products"]:
            p["stock"] = 0
            p["updated_at"] = now
        col["warehouse_stock"] = []
    else:
        col["warehouse_stock"] = clean(old.get("/warehouse-stock"))

    print("Menyimpan ke database VPS...")
    for name, docs in col.items():
        TARGET[name].delete_many({})
        if docs:
            TARGET[name].insert_many(docs)
    # stok per gudang sudah ditentukan di atas; jangan dibuat ulang dari kolom stok barang
    TARGET.migrations.update_one({"name": "product_warehouse_stock_init_v1"},
                                 {"$set": {"completed": True}}, upsert=True)

    # foto produk
    root = os.path.join(UPLOAD_DIR, "aqintani", "products")
    os.makedirs(root, exist_ok=True)

    def fetch(p):
        url = p.get("image_url") or ""
        if not url.startswith("/api/products/image-file/"):
            return None
        dest = os.path.join(root, url.rsplit("/", 1)[-1])
        if os.path.exists(dest):
            return True
        try:
            r = requests.get(base.rstrip("/") + url, timeout=60)
            r.raise_for_status()
            with open(dest, "wb") as f:
                f.write(r.content)
            return True
        except Exception:
            return False

    with ThreadPoolExecutor(6) as ex:
        res = list(ex.map(fetch, col["products"]))
    ok, fail = res.count(True), res.count(False)

    print("\n=== Selesai ===")
    print(f"  kategori  {len(col['categories'])}")
    print(f"  gudang    {len(col['warehouses'])}")
    print(f"  supplier  {len(col['suppliers'])}")
    print(f"  barang    {len(col['products'])}")
    print(f"  foto      {ok} berhasil, {fail} gagal")
    print("  stok      " + ("dikosongkan (0) - isi stok terbaru lewat menu stok/penyesuaian stok"
                            if mode == "1" else f"stok lama ({len(col['warehouse_stock'])} baris stok gudang)"))
    print("\nCatatan: barang yang baru dibuat di VPS Biznet sesudah awal November tidak ada di aplikasi lama.")


if __name__ == "__main__":
    main()
