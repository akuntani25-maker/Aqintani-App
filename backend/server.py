from fastapi import FastAPI, APIRouter
from fastapi.responses import PlainTextResponse
from starlette.middleware.cors import CORSMiddleware
from starlette.middleware.gzip import GZipMiddleware
import os
import logging
import uuid
from datetime import datetime, timezone

from database import db, create_indexes
from security import RejectMongoOperators
from auth import hash_password
from services import ensure_warehouse_stock, recalculate_product_stock

from routers import (
    auth_routes,
    product_routes,
    supplier_routes,
    transaction_routes,
    partner_routes,
    canvasser_routes,
    warehouse_routes,
    report_routes,
    admin_routes,
    loan_farmer_routes,
    shift_routes,
    vehicle_stock_routes,
)

# Dokumentasi API (/docs, /openapi.json) dimatikan: tidak perlu terlihat dari internet
app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
api_router = APIRouter(prefix="/api")

# Include all routers
api_router.include_router(auth_routes.router)
api_router.include_router(product_routes.router)
api_router.include_router(supplier_routes.router)
api_router.include_router(transaction_routes.router)
api_router.include_router(partner_routes.router)
api_router.include_router(canvasser_routes.router)
api_router.include_router(warehouse_routes.router)
api_router.include_router(report_routes.router)
api_router.include_router(admin_routes.router)
api_router.include_router(loan_farmer_routes.router)
api_router.include_router(shift_routes.router)
api_router.include_router(vehicle_stock_routes.router)

app.include_router(api_router)


# compress JSON responses (product lists, orders) — large lists shrink ~5-8x
app.add_middleware(GZipMiddleware, minimum_size=1024)

# Aplikasi dan API ada di domain yang sama, jadi CORS hanya untuk domain yang disebut di .env.
_origins = [o.strip() for o in os.environ.get('CORS_ORIGINS', '').split(',') if o.strip() and o.strip() != '*']
if _origins:
    app.add_middleware(
        CORSMiddleware,
        allow_credentials=False,
        allow_origins=_origins,
        allow_methods=["GET", "POST", "PUT", "DELETE"],
        allow_headers=["Authorization", "Content-Type"],
    )

# Tolak isi JSON yang memuat operator MongoDB ($ne, $gt, $where, ...) untuk mencegah NoSQL injection.
app.add_middleware(RejectMongoOperators)

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)


@app.get("/api/health")
async def health_check():
    return {"status": "ok"}


@app.get("/api/node")
async def node_info():
    """Server mana yang sedang melayani: 'vps' (utama) atau 'pc' (cadangan di toko).

    Dipakai penjaga tunnel supaya hanya satu server yang aktif menerima transaksi.
    """
    return {"node": os.environ.get("NODE_NAME", "vps")}


@app.get("/api/download/print-server")
async def download_print_server():
    """Skrip server cetak untuk komputer kasir (dipakai tombol unduh di halaman struk)."""
    from fastapi.responses import FileResponse
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "print_server.py")
    return FileResponse(path, filename="print_server.py", media_type="text/x-python")


async def _run_product_migration():
    """Background migration — gated by marker, batched to reduce round-trips."""
    try:
        marker = await db.migrations.find_one({"name": "product_warehouse_stock_init_v1"})
        if marker and marker.get("completed"):
            return
        logger.info("Running product/warehouse_stock migration in background...")
        products = await db.products.find({}, {"_id": 0}).to_list(10000)
        product_ids = {p["id"] for p in products}
        for p in products:
            await ensure_warehouse_stock(p["id"])
            all_wh_stock = await db.warehouse_stock.find({"product_id": p["id"]}, {"_id": 0}).to_list(10)
            total_wh = sum(s.get("stock", 0) for s in all_wh_stock)
            if total_wh == 0 and p.get("stock", 0) > 0:
                await db.warehouse_stock.update_one(
                    {"product_id": p["id"], "warehouse_id": "gudang_toko"},
                    {"$set": {"stock": p["stock"]}}
                )
            if "items_per_box" not in p:
                await db.products.update_one({"id": p["id"]}, {"$set": {"items_per_box": 1, "box_price": 0}})
            await recalculate_product_stock(p["id"])

        # Clean orphaned warehouse_stock entries — bulk by distinct product_id
        orphan_pids = await db.warehouse_stock.distinct("product_id")
        orphans = [pid for pid in orphan_pids if pid not in product_ids]
        if orphans:
            await db.warehouse_stock.delete_many({"product_id": {"$in": orphans}})

        await db.migrations.update_one(
            {"name": "product_warehouse_stock_init_v1"},
            {"$set": {"completed": True, "completed_at": datetime.now(timezone.utc).isoformat()}},
            upsert=True
        )
        logger.info("Product migration completed")
    except Exception as e:
        logger.error(f"Product migration failed: {e}")


@app.on_event("startup")
async def startup_db():
    # Init Emergent object storage (non-blocking — log if fails)
    try:
        from storage import init_storage
        logger.info(f"Foto produk disimpan di {init_storage()}")
    except Exception as e:
        logger.warning(f"Object storage init failed (uploads may fail): {e}")

    # Create database indexes for performance
    await create_indexes()

    admin_exists = await db.users.find_one({"role": "admin"})
    if not admin_exists:
        # First run on an empty database. Credentials come from .env; if no password is
        # given a random one is generated and written once to the log.
        import secrets
        admin_email = os.environ.get("ADMIN_EMAIL", "admin@aqintani.com")
        admin_password = os.environ.get("ADMIN_PASSWORD") or secrets.token_urlsafe(12)
        default_admin = {
            "id": str(uuid.uuid4()),
            "email": admin_email,
            "password": hash_password(admin_password),
            "name": "Administrator",
            "role": "admin",
            "created_at": datetime.now(timezone.utc).isoformat()
        }
        await db.users.insert_one(default_admin)
        if os.environ.get("ADMIN_PASSWORD"):
            logger.info(f"Default admin created: {admin_email} (password from ADMIN_PASSWORD)")
        else:
            logger.warning(f"Default admin created: {admin_email} / {admin_password}  <- change it after first login")

    # Seed warehouses
    wh_count = await db.warehouses.count_documents({})
    if wh_count == 0:
        await db.warehouses.insert_many([
            {"id": "gudang_utama", "name": "Gudang Utama", "unit": "dus", "sort_order": 1},
            {"id": "gudang_toko", "name": "Gudang Toko", "unit": "satuan", "sort_order": 2},
            {"id": "gudang_lainnya", "name": "Gudang Lainnya", "unit": "dus", "sort_order": 3},
        ])
        logger.info("Default warehouses created")

    # Jalankan migrasi berat (ratusan produk × puluhan round-trip Mongo) di background
    # agar uvicorn bisa langsung bind port 8001 dan readiness probe lulus.
    # Dilindungi marker agar tidak re-run di tiap boot.
    import asyncio
    asyncio.create_task(_run_product_migration())


@app.on_event("shutdown")
async def shutdown_db_client():
    pass

