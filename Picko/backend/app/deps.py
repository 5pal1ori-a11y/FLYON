import re
import time
from datetime import UTC, datetime
from typing import Annotated

from fastapi import Depends, Header, Request
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from . import cache, security
from .db import get_db
from .errors import ApiError, forbidden, unauthorized
from .models import Plan, SystemSetting, UsageCounter, User

DB = Annotated[AsyncSession, Depends(get_db)]
_DEVICE = re.compile(r"^[A-Za-z0-9\-]{8,64}$")

DEFAULT_SETTINGS: dict[str, dict] = {
    # 인앱결제가 열리기 전에는 false: 유료 기능(가격 알림 등)을 모두에게 열어 둔다
    "billing": {"enforced": False},
    "limits": {"guest_daily_ai_searches": 10, "price_check_interval_minutes": 60},
    "legal": {"privacy_url": "", "terms_url": "", "support_email": ""},
}


_settings_cache: dict[str, tuple[float, dict]] = {}
SETTINGS_TTL = 30.0  # 초. 요청마다 DB 를 다녀오지 않게 잠깐 기억한다(관리자가 바꾸면 바로 비운다)


def clear_settings_cache() -> None:
    _settings_cache.clear()


async def get_setting(db: AsyncSession, key: str) -> dict:
    hit = _settings_cache.get(key)
    if hit and time.monotonic() - hit[0] < SETTINGS_TTL:
        return dict(hit[1])
    row = await db.get(SystemSetting, key)
    value = {**DEFAULT_SETTINGS.get(key, {}), **(row.value if row else {})}
    _settings_cache[key] = (time.monotonic(), value)
    return dict(value)


def client_ip(request: Request) -> str:
    forwarded = request.headers.get("x-forwarded-for")
    return forwarded.split(",")[0].strip() if forwarded else (request.client.host if request.client else "unknown")


async def optional_user(db: DB, authorization: Annotated[str | None, Header()] = None) -> User | None:
    if not authorization or not authorization.lower().startswith("bearer "):
        return None
    user_id = security.decode_access_token(authorization[7:].strip())
    if user_id is None:
        raise unauthorized("로그인이 만료됐어요. 다시 로그인해 주세요.")
    user = await db.get(User, user_id)
    if user is None or not user.is_active:
        raise unauthorized("사용할 수 없는 계정이에요.")
    return user


async def current_user(user: Annotated[User | None, Depends(optional_user)]) -> User:
    if user is None:
        raise unauthorized()
    return user


async def admin_user(user: Annotated[User, Depends(current_user)]) -> User:
    if not user.is_admin:
        raise forbidden("관리자만 사용할 수 있어요.")
    return user


async def device_id(x_device_id: Annotated[str | None, Header()] = None) -> str | None:
    return x_device_id if x_device_id and _DEVICE.match(x_device_id) else None


OptionalUser = Annotated[User | None, Depends(optional_user)]
CurrentUser = Annotated[User, Depends(current_user)]
AdminUser = Annotated[User, Depends(admin_user)]
DeviceId = Annotated[str | None, Depends(device_id)]


def rate_limit(name: str, limit: int, window_seconds: int = 60):
    """IP(로그인 시 사용자) 기준 고정 윈도 레이트 리밋."""
    async def dependency(request: Request, user: OptionalUser):
        subject = f"u{user.id}" if user else client_ip(request)
        count = await cache.incr_window(f"{name}:{subject}", window_seconds)
        if count > limit:
            raise ApiError(429, "rate_limited", "요청이 너무 많아요. 잠시 후 다시 시도해 주세요.", {"Retry-After": str(window_seconds)})
    return Depends(dependency)


def subject_for(user: User | None, device: str | None, request: Request) -> str:
    if user:
        return f"u:{user.id}"
    return f"d:{device}" if device else f"ip:{client_ip(request)}"


async def plan_for(db: AsyncSession, user: User | None) -> Plan | None:
    return await db.get(Plan, user.tier if user else "free")


async def consume_ai_quota(db: AsyncSession, request: Request, user: User | None, device: str | None) -> dict:
    """하루 AI 검색 한도를 확인하고 1회 차감한다. {limit, used, remaining}"""
    if user:
        plan = await plan_for(db, user)
        limit = plan.daily_ai_searches if plan else 20
    else:
        limit = int((await get_setting(db, "limits"))["guest_daily_ai_searches"])
    subject, today = subject_for(user, device, request), datetime.now(UTC).date()
    stmt = insert(UsageCounter).values(subject=subject, day=today, kind="ai", count=1).on_conflict_do_update(
        index_elements=["subject", "day", "kind"], set_={"count": UsageCounter.count + 1}
    ).returning(UsageCounter.count)
    used = (await db.execute(stmt)).scalar_one()
    if used > limit:
        await db.rollback()
        hint = "" if user else " 로그인하면 더 많이 검색할 수 있어요."
        raise ApiError(429, "quota_exceeded", f"오늘 AI 검색 한도({limit}회)를 모두 썼어요.{hint}")
    await db.commit()
    return {"limit": limit, "used": used, "remaining": max(limit - used, 0)}


async def ai_usage(db: AsyncSession, request: Request, user: User | None, device: str | None) -> dict:
    if user:
        plan = await plan_for(db, user)
        limit = plan.daily_ai_searches if plan else 20
    else:
        limit = int((await get_setting(db, "limits"))["guest_daily_ai_searches"])
    row = await db.scalar(select(UsageCounter).where(
        UsageCounter.subject == subject_for(user, device, request), UsageCounter.day == datetime.now(UTC).date(), UsageCounter.kind == "ai"))
    used = row.count if row else 0
    return {"limit": limit, "used": used, "remaining": max(limit - used, 0)}
