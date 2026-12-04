"""관리자 API. 모든 엔드포인트는 is_admin 사용자만 호출할 수 있고, 변경 작업은 admin_logs 에 남는다."""
from datetime import UTC, datetime, timedelta
from typing import Annotated

from fastapi import APIRouter, Query
from pydantic import BaseModel, Field
from sqlalchemy import delete, func, select

from .. import push, worker
from ..ai import llm as llm_module
from ..config import get_settings
from ..deps import DB, DEFAULT_SETTINGS, AdminUser, clear_settings_cache, get_setting
from ..errors import ApiError, not_found
from ..models import (
    AdminLog,
    AffiliateClick,
    Category,
    DataIssue,
    Plan,
    PriceAlert,
    Product,
    ProductOffer,
    Provider,
    ProviderSyncLog,
    Search,
    Subscription,
    SystemSetting,
    User,
    Wishlist,
)
from ..providers import registry
from ..providers.base import DataPolicy

router = APIRouter(prefix="/admin", tags=["관리자"])
Limit = Annotated[int, Query(ge=1, le=200)]
Offset = Annotated[int, Query(ge=0)]


async def _log(db, admin: User, action: str, target: str | None = None, detail: dict | None = None) -> None:
    db.add(AdminLog(admin_id=admin.id, action=action, target=target, detail=detail or {}))


def _row(obj, *fields) -> dict:
    return {f: getattr(obj, f) for f in fields}


@router.get("/dashboard", summary="대시보드")
async def dashboard(admin: AdminUser, db: DB):
    day = datetime.now(UTC) - timedelta(days=1)
    week = datetime.now(UTC) - timedelta(days=7)

    async def count(model, *where):
        return await db.scalar(select(func.count()).select_from(model).where(*where))

    daily = await db.execute(
        select(func.date_trunc("day", Search.created_at).label("d"), Search.kind, func.count())
        .where(Search.created_at >= week).group_by("d", Search.kind).order_by("d"))
    settings = get_settings()
    return {
        "users": {"total": await count(User), "new_24h": await count(User, User.created_at >= day)},
        "searches": {"last_24h": await count(Search, Search.created_at >= day), "ai_24h": await count(Search, Search.created_at >= day, Search.kind.in_(["ai", "voice", "image"])),
                     "failed_24h": await count(Search, Search.created_at >= day, Search.error.is_not(None))},
        "catalog": {"products": await count(Product), "offers": await count(ProductOffer)},
        "wishlists": await count(Wishlist), "active_alerts": await count(PriceAlert, PriceAlert.is_active.is_(True)),
        "clicks_24h": await count(AffiliateClick, AffiliateClick.created_at >= day),
        "open_issues": await count(DataIssue, DataIssue.resolved.is_(False)),
        "searches_by_day": [{"day": d.date().isoformat(), "kind": k, "count": c} for d, k, c in daily.all()],
        "system": {"environment": settings.environment, "llm": "connected" if llm_module.get_llm() else "not_configured",
                   "apns": "connected" if push.configured() else "not_configured", "mock_provider": settings.mock_allowed},
    }


# ── 사용자 ─────────────────────────────────────────────────────────────
class UserAdminPatch(BaseModel):
    is_active: bool | None = None
    is_admin: bool | None = None
    tier: str | None = Field(default=None, pattern="^(free|plus|pro)$")


@router.get("/users", summary="사용자 목록")
async def users(admin: AdminUser, db: DB, q: str | None = None, limit: Limit = 50, offset: Offset = 0):
    stmt = select(User).order_by(User.id.desc())
    if q:
        stmt = stmt.where(User.email.ilike(f"%{q}%") | User.display_name.ilike(f"%{q}%"))
    rows = (await db.scalars(stmt.limit(limit).offset(offset))).all()
    return [{**_row(u, "id", "email", "display_name", "tier", "is_admin", "is_active", "created_at"), "login": "apple" if u.apple_sub else "email"} for u in rows]


@router.patch("/users/{user_id}", summary="사용자 상태·등급 변경")
async def patch_user(user_id: int, body: UserAdminPatch, admin: AdminUser, db: DB):
    user = await db.get(User, user_id)
    if user is None:
        raise not_found("사용자")
    changes = body.model_dump(exclude_none=True)
    if user.id == admin.id and (changes.get("is_admin") is False or changes.get("is_active") is False):
        raise ApiError(409, "self_lockout", "자기 자신의 관리자 권한은 해제할 수 없어요.")
    for key, value in changes.items():
        setattr(user, key, value)
    await _log(db, admin, "user.update", f"user:{user_id}", changes)
    await db.commit()
    return _row(user, "id", "email", "tier", "is_admin", "is_active")


# ── 상품 ───────────────────────────────────────────────────────────────
@router.get("/products", summary="저장된 상품(공급처 캐시)")
async def products(admin: AdminUser, db: DB, q: str | None = None, limit: Limit = 50, offset: Offset = 0):
    stmt = select(Product).order_by(Product.id.desc())
    if q:
        stmt = stmt.where(Product.canonical_name.ilike(f"%{q}%"))
    rows = (await db.scalars(stmt.limit(limit).offset(offset))).unique().all()
    return [{**_row(p, "id", "canonical_name", "model_number", "match_key", "category_id", "is_mock", "updated_at"),
             "brand": p.brand.name if p.brand else None, "offers": len(p.offers),
             "lowest_price": min((o.price for o in p.offers if o.price is not None), default=None)} for p in rows]


@router.delete("/products/{product_id}", status_code=204, summary="상품 삭제(잘못 병합된 상품 정리)")
async def delete_product(product_id: int, admin: AdminUser, db: DB):
    await db.execute(delete(Product).where(Product.id == product_id))
    await _log(db, admin, "product.delete", f"product:{product_id}")
    await db.commit()


# ── 카테고리 ───────────────────────────────────────────────────────────
class CategoryBody(BaseModel):
    parent_id: int | None = None
    slug: str = Field(pattern="^[a-z0-9-]{2,80}$")
    name: str = Field(min_length=1, max_length=80)
    icon: str | None = Field(default=None, max_length=60)
    search_keyword: str | None = Field(default=None, max_length=120)
    compare_attributes: list[dict] = []
    sort_order: int = 0
    is_active: bool = True


@router.get("/categories", summary="카테고리(비활성 포함)")
async def admin_categories(admin: AdminUser, db: DB):
    rows = (await db.scalars(select(Category).order_by(Category.parent_id.nulls_first(), Category.sort_order, Category.id))).all()
    return [_row(c, "id", "parent_id", "slug", "name", "icon", "search_keyword", "compare_attributes", "sort_order", "is_active") for c in rows]


@router.post("/categories", status_code=201, summary="카테고리 추가")
async def create_category(body: CategoryBody, admin: AdminUser, db: DB):
    if await db.scalar(select(Category).where(Category.slug == body.slug)):
        raise ApiError(409, "slug_taken", "이미 있는 slug 예요.")
    category = Category(**body.model_dump())
    db.add(category)
    await _log(db, admin, "category.create", body.slug)
    await db.commit()
    return {"id": category.id}


@router.put("/categories/{category_id}", summary="카테고리 수정")
async def update_category(category_id: int, body: CategoryBody, admin: AdminUser, db: DB):
    category = await db.get(Category, category_id)
    if category is None:
        raise not_found("카테고리")
    if body.parent_id == category_id:
        raise ApiError(422, "validation_error", "자기 자신을 상위 카테고리로 지정할 수 없어요.")
    if await db.scalar(select(Category.id).where(Category.slug == body.slug, Category.id != category_id)):
        raise ApiError(409, "conflict", "이미 사용 중인 slug 예요.")
    parent_id = body.parent_id
    while parent_id is not None:  # 하위 카테고리를 상위로 지정하면 순환이 생긴다
        if parent_id == category_id:
            raise ApiError(422, "validation_error", "하위 카테고리를 상위 카테고리로 지정할 수 없어요.")
        parent = await db.get(Category, parent_id)
        parent_id = parent.parent_id if parent else None
    for key, value in body.model_dump().items():
        setattr(category, key, value)
    await _log(db, admin, "category.update", body.slug)
    await db.commit()
    return {"id": category.id}


@router.delete("/categories/{category_id}", status_code=204, summary="카테고리 삭제(하위 포함)")
async def delete_category(category_id: int, admin: AdminUser, db: DB):
    if await db.get(Category, category_id) is None:
        raise not_found("카테고리")
    await db.execute(delete(Category).where(Category.id == category_id))
    await _log(db, admin, "category.delete", f"category:{category_id}")
    await db.commit()


# ── 공급처 ─────────────────────────────────────────────────────────────
class ProviderPatch(BaseModel):
    is_enabled: bool | None = None
    data_policy: dict | None = None
    notes: str | None = None


def _provider_out(p: Provider) -> dict:
    adapter = registry.get_adapter(p.code)
    return {**_row(p, "id", "code", "name", "is_enabled", "notes", "last_health_status", "last_health_detail", "last_health_at"),
            "data_policy": DataPolicy.from_dict(p.data_policy).to_dict(), "configured": bool(adapter and adapter.configured),
            "available": adapter is not None}


@router.get("/providers", summary="데이터 공급처 + 연결 상태")
async def providers(admin: AdminUser, db: DB):
    return [_provider_out(p) for p in (await db.scalars(select(Provider).order_by(Provider.id))).all()]


@router.patch("/providers/{provider_id}", summary="공급처 활성화·데이터 정책 변경")
async def patch_provider(provider_id: int, body: ProviderPatch, admin: AdminUser, db: DB):
    provider = await db.get(Provider, provider_id)
    if provider is None:
        raise not_found("공급처")
    if body.is_enabled is not None:
        provider.is_enabled = body.is_enabled
    if body.data_policy is not None:
        try:
            provider.data_policy = DataPolicy.from_dict({**provider.data_policy, **body.data_policy}).to_dict()
        except TypeError as exc:
            raise ApiError(422, "validation_error", "데이터 정책 형식이 올바르지 않아요.") from exc
    if body.notes is not None:
        provider.notes = body.notes
    await _log(db, admin, "provider.update", provider.code, body.model_dump(exclude_none=True))
    await db.commit()
    return _provider_out(provider)


@router.post("/providers/{provider_id}/health", summary="공급처 API 연결 점검(실제 호출 1회)")
async def provider_health(provider_id: int, admin: AdminUser, db: DB):
    provider = await db.get(Provider, provider_id)
    if provider is None:
        raise not_found("공급처")
    adapter = registry.get_adapter(provider.code)
    if adapter is None:
        status, detail = "unavailable", "이 환경에서는 사용할 수 없는 공급처예요."
    else:
        health = await adapter.check_health()
        status, detail = health.status, health.detail
    provider.last_health_status, provider.last_health_detail, provider.last_health_at = status, detail, datetime.now(UTC)
    db.add(ProviderSyncLog(provider_id=provider.id, operation="health", status="ok" if status == "ok" else "error", error=detail or None))
    await db.commit()
    return _provider_out(provider)


@router.get("/provider-logs", summary="공급처 호출 로그")
async def provider_logs(admin: AdminUser, db: DB, status: str | None = None, limit: Limit = 100, offset: Offset = 0):
    stmt = select(ProviderSyncLog, Provider.code).join(Provider).order_by(ProviderSyncLog.id.desc())
    if status:
        stmt = stmt.where(ProviderSyncLog.status == status)
    rows = (await db.execute(stmt.limit(limit).offset(offset))).all()
    return [{**_row(log, "id", "operation", "status", "http_status", "latency_ms", "result_count", "error", "created_at"), "provider": code} for log, code in rows]


# ── 로그 ───────────────────────────────────────────────────────────────
@router.get("/searches", summary="검색 로그 (kind=ai 로 AI 요청 로그)")
async def searches(admin: AdminUser, db: DB, kind: str | None = None, errors_only: bool = False, limit: Limit = 100, offset: Offset = 0):
    stmt = select(Search).order_by(Search.id.desc())
    if kind == "ai":
        stmt = stmt.where(Search.kind.in_(["ai", "voice", "image"]))
    elif kind:
        stmt = stmt.where(Search.kind == kind)
    if errors_only:
        stmt = stmt.where(Search.error.is_not(None))
    rows = (await db.scalars(stmt.limit(limit).offset(offset))).all()
    return [_row(s, "id", "user_id", "query", "kind", "filters", "result_count", "mode", "latency_ms", "error", "created_at") for s in rows]


@router.get("/data-issues", summary="상품·가격 데이터 오류")
async def data_issues(admin: AdminUser, db: DB, kind: str | None = None, resolved: bool = False, limit: Limit = 100, offset: Offset = 0):
    stmt = select(DataIssue).where(DataIssue.resolved.is_(resolved)).order_by(DataIssue.id.desc())
    if kind:
        stmt = stmt.where(DataIssue.kind == kind)
    rows = (await db.scalars(stmt.limit(limit).offset(offset))).all()
    return [_row(i, "id", "kind", "provider_code", "offer_id", "detail", "resolved", "created_at") for i in rows]


@router.post("/data-issues/{issue_id}/resolve", status_code=204)
async def resolve_issue(issue_id: int, admin: AdminUser, db: DB):
    issue = await db.get(DataIssue, issue_id)
    if issue is None:
        raise not_found("오류 항목")
    issue.resolved = True
    await db.commit()


@router.get("/clicks", summary="제휴 클릭 통계")
async def clicks(admin: AdminUser, db: DB, days: Annotated[int, Query(ge=1, le=90)] = 30):
    since = datetime.now(UTC) - timedelta(days=days)
    by_provider = await db.execute(
        select(Provider.name, func.count(), func.count().filter(AffiliateClick.is_affiliate), func.coalesce(func.sum(AffiliateClick.commission), 0))
        .join(Provider, Provider.id == AffiliateClick.provider_id).where(AffiliateClick.created_at >= since).group_by(Provider.name))
    by_day = await db.execute(
        select(func.date_trunc("day", AffiliateClick.created_at).label("d"), func.count()).where(AffiliateClick.created_at >= since).group_by("d").order_by("d"))
    return {
        "by_provider": [{"provider": n, "clicks": c, "affiliate_clicks": a, "confirmed_commission": float(m)} for n, c, a, m in by_provider.all()],
        "by_day": [{"day": d.date().isoformat(), "clicks": c} for d, c in by_day.all()],
        "note": "확정 수수료는 공급처 리포트 연동 후 집계됩니다. 현재는 클릭 수만 집계해요.",
    }


# ── 구독 ───────────────────────────────────────────────────────────────
class PlanPatch(BaseModel):
    name: str | None = None
    price_krw: int | None = Field(default=None, ge=0)
    daily_ai_searches: int | None = Field(default=None, ge=0)
    max_wishlist: int | None = Field(default=None, ge=0)
    price_alerts_enabled: bool | None = None
    features: list[str] | None = None
    apple_product_id: str | None = None
    is_active: bool | None = None


@router.get("/subscriptions", summary="구독 통계 + 요금제")
async def subscriptions(admin: AdminUser, db: DB):
    tiers = await db.execute(select(User.tier, func.count()).group_by(User.tier))
    active = await db.execute(select(Subscription.plan_code, func.count()).where(Subscription.status == "active").group_by(Subscription.plan_code))
    plans = (await db.scalars(select(Plan).order_by(Plan.sort_order))).all()
    active_map = dict(active.all())
    return {
        "users_by_tier": dict(tiers.all()), "active_subscriptions": active_map,
        "estimated_mrr_krw": sum(p.price_krw * active_map.get(p.code, 0) for p in plans),
        "plans": [_row(p, "code", "name", "price_krw", "daily_ai_searches", "max_wishlist", "price_alerts_enabled", "features", "apple_product_id", "is_active") for p in plans],
        "note": "App Store 인앱결제 서버 검증은 아직 연결되지 않았어요. 구독 수는 0 으로 표시될 수 있어요.",
    }


@router.patch("/plans/{code}", summary="요금제 가격·한도 변경")
async def patch_plan(code: str, body: PlanPatch, admin: AdminUser, db: DB):
    plan = await db.get(Plan, code)
    if plan is None:
        raise not_found("요금제")
    changes = body.model_dump(exclude_none=True)
    for key, value in changes.items():
        setattr(plan, key, value)
    await _log(db, admin, "plan.update", code, changes)
    await db.commit()
    return _row(plan, "code", "name", "price_krw", "daily_ai_searches", "max_wishlist", "price_alerts_enabled", "features", "apple_product_id", "is_active")


# ── 시스템 ─────────────────────────────────────────────────────────────
@router.get("/settings", summary="시스템 설정")
async def settings(admin: AdminUser, db: DB):
    return {key: await get_setting(db, key) for key in DEFAULT_SETTINGS}


@router.put("/settings/{key}", summary="시스템 설정 변경")
async def put_setting(key: str, body: dict, admin: AdminUser, db: DB):
    if key not in DEFAULT_SETTINGS:
        raise not_found("설정")
    unknown = set(body) - set(DEFAULT_SETTINGS[key])
    if unknown:
        raise ApiError(422, "validation_error", f"알 수 없는 항목: {', '.join(sorted(unknown))}")
    row = await db.get(SystemSetting, key)
    if row is None:
        db.add(SystemSetting(key=key, value=body))
    else:
        row.value = {**row.value, **body}
    await _log(db, admin, "setting.update", key, body)
    await db.commit()
    clear_settings_cache()
    return await get_setting(db, key)


@router.post("/jobs/price-check", summary="가격 확인 작업 즉시 실행")
async def run_price_check(admin: AdminUser, db: DB):
    stats = await worker.run_price_check(db)
    await _log(db, admin, "job.price_check", detail=stats)
    await db.commit()
    return stats


@router.post("/jobs/purge", summary="보관 기한이 지난 공급처 데이터 삭제")
async def run_purge(admin: AdminUser, db: DB):
    removed = await worker.purge_expired(db)
    await _log(db, admin, "job.purge", detail={"removed": removed})
    await db.commit()
    return {"removed": removed}


@router.get("/logs", summary="관리자 작업 로그")
async def admin_logs(admin: AdminUser, db: DB, limit: Limit = 100, offset: Offset = 0):
    rows = (await db.execute(select(AdminLog, User.email).outerjoin(User, User.id == AdminLog.admin_id).order_by(AdminLog.id.desc()).limit(limit).offset(offset))).all()
    return [{**_row(log, "id", "action", "target", "detail", "created_at"), "admin": email} for log, email in rows]
