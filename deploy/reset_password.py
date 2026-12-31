"""Ganti password satu akun langsung di database (bila lupa password / tidak bisa login).
Dijalankan oleh reset-password.sh di dalam kontainer backend."""
import getpass
import os
import sys
import time

from passlib.context import CryptContext
from pymongo import MongoClient

db = MongoClient(os.environ["MONGO_URL"])[os.environ.get("DB_NAME", "aqintani")]
users = list(db.users.find({}, {"_id": 0, "email": 1, "role": 1, "name": 1}))
if not users:
    sys.exit("Belum ada akun di database ini.")
print("\nAkun yang ada:")
for u in users:
    print(f"  - {u.get('email')}  ({u.get('role')}, {u.get('name', '')})")

email = input("\nEmail akun yang akan diganti passwordnya: ").strip()
user = db.users.find_one({"email": {"$regex": f"^{__import__('re').escape(email)}$", "$options": "i"}})
if not user:
    sys.exit("Email itu tidak ada di daftar di atas.")
pw = getpass.getpass("Password baru (min. 8 karakter, tidak tampil): ")
if len(pw) < 8:
    sys.exit("Password minimal 8 karakter. Dibatalkan.")
if getpass.getpass("Ulangi password baru: ") != pw:
    sys.exit("Password tidak sama. Dibatalkan.")
db.users.update_one({"id": user["id"]}, {"$set": {
    "password": CryptContext(schemes=["bcrypt"], deprecated="auto").hash(pw),
    "password_changed_at": int(time.time()),
}})
print(f"\nPassword {user['email']} sudah diganti. Silakan login dengan password baru.")
