import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from sqlalchemy import text

from . import cache, errors, seed
from .config import get_settings
from .db import dispose_engine, session_factory
from .providers import registry
from .routers import admin, ai, auth, cart, catalog, shopping, users

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
log = logging.getLogger("picko")
ADMIN_DIR = Path(__file__).parent / "admin_static"


@asynccontextmanager
async def lifespan(_: FastAPI):
    settings = get_settings()
    settings.validate_for_production()
    async with session_factory()() as db:
        await seed.run(db)
        await registry.sync_provider_rows(db)
    yield
    await cache.close()
    await dispose_engine()


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title=f"{settings.brand_name} API", version="0.1.0", lifespan=lifespan,
        description="AI 쇼핑 에이전트 API. 오류 응답은 항상 `{\"error\": {\"code\", \"message\"}}` 형식입니다.",
        docs_url="/docs", openapi_url="/openapi.json",
    )
    errors.install(app)
    origins = [o.strip() for o in settings.cors_origins.split(",") if o.strip()]
    if origins:
        app.add_middleware(CORSMiddleware, allow_origins=origins, allow_methods=["*"], allow_headers=["*"])

    @app.middleware("http")
    async def security_headers(request: Request, call_next):
        try:
            response = await call_next(request)
        except Exception:
            log.exception("처리되지 않은 오류: %s %s", request.method, request.url.path)  # 본문·헤더(개인정보)는 남기지 않는다
            return JSONResponse({"error": {"code": "internal_error", "message": "서버에 문제가 생겼어요. 잠시 후 다시 시도해 주세요."}}, status_code=500)
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Referrer-Policy"] = "no-referrer"
        if request.url.path.startswith("/admin"):
            response.headers["X-Frame-Options"] = "DENY"
            response.headers["Cache-Control"] = "no-store"
            response.headers["Content-Security-Policy"] = "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' https: data:"
        return response

    for router in (auth.router, users.router, catalog.router, ai.router, shopping.router, cart.router, admin.router):
        app.include_router(router, prefix="/api/v1")

    @app.get("/health", tags=["시스템"], summary="헬스 체크")
    async def health():
        async with session_factory()() as db:
            await db.execute(text("select 1"))
        return {"status": "ok", "environment": settings.environment}

    @app.get("/api/v1/config", tags=["시스템"], summary="앱 공개 설정(브랜드, 법적 고지 링크, 연결 상태)")
    async def public_config():
        from .ai import llm as llm_module
        from .deps import get_setting
        async with session_factory()() as db:
            legal = await get_setting(db, "legal")
            billing = await get_setting(db, "billing")
            providers = await registry.active_providers(db)
        return {
            "brand_name": settings.brand_name, "legal": legal, "billing_enforced": billing["enforced"],
            "product_data": "connected" if providers else "pending", "ai": "llm" if llm_module.get_llm() else "rules",
            "has_sample_data": any(row.code == "mock" for row, _ in providers),
            "providers": [{"code": row.code, "name": row.name, "is_affiliate": bool(row.data_policy.get("affiliate"))} for row, _ in providers],
        }

    @app.get("/admin", include_in_schema=False)
    @app.get("/admin/", include_in_schema=False)
    async def admin_page():
        return FileResponse(ADMIN_DIR / "index.html")

    @app.get("/admin/{asset}", include_in_schema=False)
    async def admin_asset(asset: str):
        path = (ADMIN_DIR / asset).resolve()
        if path.parent != ADMIN_DIR.resolve() or not path.is_file():
            return JSONResponse({"error": {"code": "not_found", "message": "not found"}}, status_code=404)
        return FileResponse(path)

    return app


app = create_app()
