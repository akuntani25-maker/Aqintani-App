"""Gabungkan data dari backup server lain (mis. VPS Biznet) ke database server ini TANPA menghapus apa pun.

Dijalankan oleh merge-from-backup.sh. Backup sumber sudah dipulihkan ke database sementara
(SRC_DB, mis. "biznet_merge"); database tujuan (DB_NAME) adalah data server ini.

Aturan:
- Semua data server ini tetap utuh; tidak ada yang dihapus.
- Data master (gudang, kategori, supplier, barang, kios, kanvaser, kendaraan, petani, pengguna)
  dicocokkan dengan id yang sama, lalu dengan nama (pengguna: email). Bila cocok, data server ini
  yang dipakai (harga, stok, password); kolom yang kosong di sini diisi dari sumber (mis. foto, barcode).
  Pengecualian: supplier barang memakai supplier dari sumber.
  Bila tidak cocok, data sumber ditambahkan.
- Stok: barang yang cocok memakai stok server ini; barang baru membawa stoknya dari sumber.
- Riwayat (transaksi, pesanan, pembelian, pembayaran, log, dll.) dari sumber ditambahkan semua,
  dengan rujukan id disesuaikan ke data server ini.

  python merge_from_backup.py            -> laporan saja (tidak mengubah apa pun)
  python merge_from_backup.py --apply    -> laporan, konfirmasi, lalu menggabungkan
"""
import hashlib
import json
import os
import re
import sys
import uuid
from datetime import datetime, timezone

from pymongo import MongoClient

client = MongoClient(os.environ["MONGO_URL"])
DST = client[os.environ.get("DB_NAME", "aqintani")]
SRC = client[os.environ.get("SRC_DB", "biznet_merge")]


def norm(s):
    return re.sub(r"\s+", " ", str(s or "")).strip().lower()


def plate(d):
    return re.sub(r"\s+", "", str(d.get("plate_number") or "")).upper()


# koleksi master: (nama, fungsi kunci alami)
MASTERS = [
    ("warehouses", lambda d: norm(d.get("name"))),
    ("categories", lambda d: norm(d.get("name"))),
    ("suppliers", lambda d: norm(d.get("name"))),
    ("canvassers", lambda d: norm(d.get("name"))),
    ("vehicles", lambda d: plate(d) or norm(d.get("name"))),
    ("partner_stores", lambda d: norm(d.get("name"))),
    ("farmers", lambda d: norm(d.get("name"))),
    ("products", lambda d: norm(d.get("name"))),
    ("users", lambda d: norm(d.get("email"))),
]
MASTER_NAMES = {m for m, _ in MASTERS}
STATE = {"warehouse_stock", "vehicle_stock", "partner_prices", "store_settings", "migrations"}
NEVER_FILL = {"id", "_id", "password", "stock", "current_debt", "created_at", "updated_at"}
# kolom yang untuk data yang cocok justru memakai nilai SUMBER (bila sumber tidak kosong):
# supplier barang di server ini hasil impor massal dengan satu supplier, yang benar ada di sumber
PREFER_SOURCE = {"products": {"supplier_id"}}
LABEL = {
    "warehouses": "Gudang", "categories": "Kategori", "suppliers": "Supplier", "canvassers": "Kanvaser",
    "vehicles": "Kendaraan", "partner_stores": "Kios mitra", "farmers": "Petani", "products": "Barang",
    "users": "Akun pengguna", "warehouse_stock": "Stok per gudang", "vehicle_stock": "Stok mobil box",
    "partner_prices": "Harga khusus kios", "transactions": "Transaksi kasir", "partner_orders": "Pesanan kios",
    "purchases": "Pembelian supplier", "payment_history": "Riwayat pembayaran", "audit_log": "Log aktivitas",
    "price_history": "Riwayat harga", "stock_transfers": "Transfer stok", "stock_adjustments": "Penyesuaian stok",
    "returns": "Retur", "shifts": "Shift kasir", "farmer_transactions": "Transaksi petani",
    "farmer_payments": "Pembayaran petani", "personal_loans": "Piutang pribadi", "loan_payments": "Pembayaran piutang",
    "canvasser_expenses": "Biaya kanvaser", "pos_returns": "Retur kasir",
}


def empty(v):
    return v is None or v == "" or v == [] or v == {}


def strip_id(d):
    return {k: v for k, v in d.items() if k != "_id"}


def doc_key(d):
    """id dokumen, atau sidik jari isinya bila tidak punya id."""
    if d.get("id"):
        return "id:" + str(d["id"])
    return "h:" + hashlib.sha1(json.dumps(strip_id(d), sort_keys=True, default=str).encode()).hexdigest()


class Remap:
    """Ganti setiap nilai yang sama persis dengan id sumber yang sudah dipetakan ke id tujuan."""

    def __init__(self):
        self.m = {}

    def add(self, src_id, dst_id):
        if src_id and dst_id and src_id != dst_id:
            self.m[src_id] = dst_id

    def __call__(self, v):
        if isinstance(v, dict):
            return {k: self(x) for k, x in v.items()}
        if isinstance(v, list):
            return [self(x) for x in v]
        if isinstance(v, str) and v in self.m:
            return self.m[v]
        return v


def stock_total(db, pid):
    rows = list(db.warehouse_stock.find({"product_id": pid}, {"_id": 0, "stock": 1}))
    if rows:
        return sum(float(r.get("stock") or 0) for r in rows)
    p = db.products.find_one({"id": pid}, {"_id": 0, "stock": 1}) or {}
    return float(p.get("stock") or 0)


def plan():
    remap = Remap()
    P = {"masters": {}, "history": {}, "report": [], "notes": [], "zero_stock": []}

    # ---------- 1. data master: cocokkan ----------
    for name, keyf in MASTERS:
        dst = [strip_id(d) for d in DST[name].find()]
        src = [strip_id(d) for d in SRC[name].find()]
        by_id = {d.get("id"): d for d in dst if d.get("id")}
        by_key = {}
        for d in dst:
            by_key.setdefault(keyf(d), d)
        matched, added = [], []
        for s in src:
            t = by_id.get(s.get("id"))
            if t is None:
                k = keyf(s)
                t = by_key.get(k) if k else None
            if t is not None:
                matched.append((s, t))
                remap.add(s.get("id"), t.get("id"))
            else:
                added.append(s)
                k = keyf(s)
                if k:
                    by_key.setdefault(k, s)   # cegah duplikat di dalam sumber sendiri
        P["masters"][name] = {"matched": matched, "added": added}
        P["report"].append((name, len(dst), len(src), len(matched), len(added)))

    # ---------- 2. hal yang perlu diperhatikan ----------
    diff_price = []
    for s, t in P["masters"]["products"]["matched"]:
        if float(s.get("price") or 0) != float(t.get("price") or 0):
            diff_price.append(f"{t.get('name')}: dipakai Rp{float(t.get('price') or 0):,.0f} (sumber Rp{float(s.get('price') or 0):,.0f})")
        if stock_total(DST, t["id"]) == 0 and stock_total(SRC, s["id"]) > 0:
            P["zero_stock"].append((s, t))
    if diff_price:
        P["notes"].append((f"{len(diff_price)} barang beda harga; dipakai harga server ini", diff_price))
    sup_name = {d.get("id"): d.get("name") for d in list(DST.suppliers.find()) + list(SRC.suppliers.find())}
    diff_sup = []
    for s, t in P["masters"]["products"]["matched"]:
        new = remap(s.get("supplier_id"))
        if new and new != t.get("supplier_id"):
            diff_sup.append(f"{t.get('name')}: {sup_name.get(t.get('supplier_id')) or '(kosong)'} -> {sup_name.get(new, new)}")
    if diff_sup:
        P["notes"].append((f"{len(diff_sup)} barang memakai supplier dari sumber", diff_sup))
    for coll, label in (("partner_stores", "kios"), ("farmers", "petani")):
        diff = [f"{t.get('name')}: dipakai Rp{float(t.get('current_debt') or 0):,.0f} (sumber Rp{float(s.get('current_debt') or 0):,.0f})"
                for s, t in P["masters"][coll]["matched"]
                if float(s.get("current_debt") or 0) != float(t.get("current_debt") or 0)]
        if diff:
            P["notes"].append((f"{len(diff)} {label} ada di kedua server dengan saldo hutang berbeda; dipakai saldo server ini "
                               f"(periksa & sesuaikan bila perlu)", diff))

    # ---------- 3. riwayat ----------
    skip = MASTER_NAMES | STATE
    for name in sorted(SRC.list_collection_names()):
        if name in skip or name.startswith("system."):
            continue
        have = {doc_key(strip_id(d)) for d in DST[name].find()}
        # sidik jari dihitung setelah rujukan disesuaikan, supaya penggabungan ulang tidak menggandakan data
        new = [d for d in (strip_id(x) for x in SRC[name].find()) if doc_key(remap(d)) not in have]
        P["history"][name] = new
        P["report"].append((name, DST[name].count_documents({}), SRC[name].count_documents({}), None, len(new)))
    return P, remap


def apply(P, remap, use_src_stock_for_zero):
    now = datetime.now(timezone.utc).isoformat()
    added_products = {s["id"] for s in P["masters"]["products"]["added"]}

    # data master baru
    for name, _ in MASTERS:
        docs = [remap(d) for d in P["masters"][name]["added"]]
        if docs:
            DST[name].insert_many(docs)
        # isi kolom yang kosong di data server ini dari sumber
        for s, t in P["masters"][name]["matched"]:
            fill = {k: remap(v) for k, v in s.items()
                    if k not in NEVER_FILL and not empty(v) and empty(t.get(k))}
            for k in PREFER_SOURCE.get(name, ()):
                if not empty(s.get(k)) and remap(s.get(k)) != t.get(k):
                    fill[k] = remap(s.get(k))
            if fill:
                DST[name].update_one({"id": t["id"]}, {"$set": fill})

    # stok per gudang: barang baru membawa stoknya; barang yang cocok tetap stok server ini
    zero = {s["id"]: t for s, t in P["zero_stock"]} if use_src_stock_for_zero else {}
    rows = []
    for r in SRC.warehouse_stock.find():
        r = strip_id(r)
        if r.get("product_id") in added_products or r.get("product_id") in zero:
            rows.append(remap(r))
    for r in rows:
        DST.warehouse_stock.update_one({"product_id": r["product_id"], "warehouse_id": r["warehouse_id"]},
                                       {"$set": r}, upsert=True)
    for sid, t in zero.items():
        src_p = SRC.products.find_one({"id": sid}, {"_id": 0, "stock": 1}) or {}
        DST.products.update_one({"id": t["id"]}, {"$set": {"stock": src_p.get("stock", 0), "updated_at": now}})

    # stok mobil box: kendaraan yang sudah punya stok di server ini tidak diubah
    busy = {r.get("vehicle_id") for r in DST.vehicle_stock.find({}, {"vehicle_id": 1})}
    have = {r.get("id") for r in DST.vehicle_stock.find({}, {"id": 1})}
    vs = [remap(strip_id(r)) for r in SRC.vehicle_stock.find()]
    vs = [r for r in vs if r.get("id") not in have and r.get("vehicle_id") not in busy]
    if vs:
        DST.vehicle_stock.insert_many(vs)

    # harga khusus kios: yang sudah ada di server ini tidak diubah
    for r in SRC.partner_prices.find():
        r = remap(strip_id(r))
        q = {"partner_store_id": r.get("partner_store_id"), "product_id": r.get("product_id")}
        if not DST.partner_prices.find_one(q):
            DST.partner_prices.insert_one(r)

    # pengaturan toko: isi yang kosong saja
    s = SRC.store_settings.find_one({}, {"_id": 0})
    t = DST.store_settings.find_one({})
    if s and not t:
        DST.store_settings.insert_one(remap(s))
    elif s and t:
        fill = {k: v for k, v in s.items() if k != "id" and not empty(v) and empty(t.get(k))}
        if fill:
            DST.store_settings.update_one({"_id": t["_id"]}, {"$set": fill})

    for m in SRC.migrations.find({}, {"_id": 0}):
        if m.get("name") and not DST.migrations.find_one({"name": m["name"]}):
            DST.migrations.insert_one(m)

    # riwayat
    for name, docs in P["history"].items():
        if docs:
            DST[name].insert_many([remap(d) for d in docs])

    DST.audit_log.insert_one({
        "id": str(uuid.uuid4()), "user_id": "", "user_name": "Sistem (gabung data)", "user_role": "admin",
        "action": "GABUNG_DATA", "entity_type": "database", "entity_id": os.environ.get("SRC_LABEL", "backup"),
        "details": {"ditambahkan": {n: c for n, _, _, _, c in P["report"] if c}}, "timestamp": now,
    })


def show(P):
    print("\n=== LAPORAN PENGGABUNGAN (belum ada yang diubah) ===\n")
    print(f"{'Data':26}{'Server ini':>12}{'Sumber':>10}{'Sudah sama':>12}{'Ditambahkan':>13}")
    print("-" * 73)
    for name, nd, ns, nm, na in P["report"]:
        if nd == 0 and ns == 0:
            continue
        print(f"{LABEL.get(name, name):26}{nd:>12}{ns:>10}{('-' if nm is None else nm):>12}{na:>13}")
    for title, lines in P["notes"]:
        print(f"\nCatatan: {title}:")
        for line in lines[:15]:
            print("   - " + line)
        if len(lines) > 15:
            print(f"   ... dan {len(lines) - 15} lainnya")
    if P["zero_stock"]:
        print(f"\nCatatan: {len(P['zero_stock'])} barang stoknya 0 di server ini tetapi ada stoknya di sumber, mis.:")
        for s, t in P["zero_stock"][:10]:
            print(f"   - {t.get('name')}: stok sumber {stock_total(SRC, s['id']):g}")


def main():
    if SRC.products.count_documents({}) == 0 and SRC.users.count_documents({}) == 0:
        sys.exit("Database sumber kosong. Pastikan file backup benar.")
    P, remap = plan()
    show(P)
    if "--apply" not in sys.argv:
        return
    print()
    use_zero = False
    if P["zero_stock"]:
        use_zero = input(f"Pakai stok sumber untuk {len(P['zero_stock'])} barang yang stoknya 0 di server ini? (y/T): ").strip().lower() == "y"
    if input("Ketik GABUNG untuk menggabungkan data di atas: ").strip() != "GABUNG":
        sys.exit("Dibatalkan. Tidak ada yang diubah.")
    apply(P, remap, use_zero)
    print("\nSelesai. Semua data server ini tetap ada; data dari sumber sudah ditambahkan.")


if __name__ == "__main__":
    main()
