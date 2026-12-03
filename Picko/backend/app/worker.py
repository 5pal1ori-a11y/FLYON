"""백그라운드 작업: 가격 추적(알림) · 보관 기한이 지난 공급처 데이터 삭제.

실행:  python -m app.worker
작업 큐(Celery 등)를 두지 않고 단일 asyncio 루프로 돌린다(1인 운영 기준. docs/ARCHITECTURE.md 결정 기록 참고).
"""
import asyncio
import logging
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from . import cache, catalog, push
from .ai.intent import won
from .db import session_factory
from .deps import get_setting
from .models import (
    ComparisonItem,
    DataIssue,
    NotificationToken,
    PriceAlert,
    PriceHistory,
    Product,
    ProductOffer,
    Provider,
    ProviderSyncLog,
    Wishlist,
)
from .providers import registry
from .providers.base import DataPolicy, ProviderError

log = logging.getLogger("picko.worker")


async def run_price_check(db: AsyncSession) -> dict:
    """활성 알림의 상품 가격을 '공급처가 추적을 허용한 오퍼'에 한해 다시 조회하고, 목표가 도달 시 알린다."""
    stats = {"checked": 0, "triggered": 0, "pushed": 0, "skipped_unsupported": 0, "errors": 0}
    alerts = (await db.scalars(select(PriceAlert).where(PriceAlert.is_active.is_(True), PriceAlert.status != "triggered"))).all()
    by_product: dict[int, list[PriceAlert]] = {}
    for alert in alerts:
        by_product.setdefault(alert.product_id, []).append(alert)
    now = datetime.now(UTC)
    for product in await catalog.load_products(db, list(by_product)):
        trackable = [o for o in product.offers if DataPolicy.from_dict(o.provider.data_policy).price_tracking and o.provider.is_enabled]
        product_alerts = by_product[product.id]
        if not trackable:
            for alert in product_alerts:
                alert.status = "unsupported"
            stats["skipped_unsupported"] += len(product_alerts)
            continue
        refreshed = False
        for offer in trackable:
            adapter = registry.get_adapter(offer.provider.code)
            if adapter is None or not adapter.configured:
                continue
            policy = DataPolicy.from_dict(offer.provider.data_policy)
            limited = False
            for limit, window in ((policy.rate_limit_per_minute, 60), (policy.rate_limit_per_hour, 3600), (policy.rate_limit_per_day, 86400)):
                if limit > 0 and await cache.incr_window(f"provider:{offer.provider.code}:{window}", window) > limit:
                    limited = True
            if limited:
                continue
            try:
                raw = await adapter.get_offer(offer.external_product_id, hint_title=offer.title.removeprefix("[샘플] "))
            except ProviderError as exc:
                stats["errors"] += 1
                db.add(ProviderSyncLog(provider_id=offer.provider_id, operation="price_check", status="error", error=str(exc), http_status=exc.http_status))
                continue
            if raw is None or raw.price is None:
                db.add(DataIssue(kind="price", provider_code=offer.provider.code, offer_id=offer.id, detail="가격 재조회 실패(상품을 찾지 못함)"))
                continue
            if policy.price_history and raw.price != offer.price:
                db.add(PriceHistory(offer_id=offer.id, price=raw.price, shipping_fee=raw.shipping_fee, discount_price=raw.discount_price))
            offer.price, offer.discount_price, offer.shipping_fee = raw.price, raw.discount_price, raw.shipping_fee
            offer.availability_status, offer.data_updated_at = raw.availability, raw.fetched_at or now
            refreshed = True
        if not refreshed:
            continue
        prices = [catalog.effective_price(o) for o in trackable if catalog.effective_price(o) is not None]
        lowest = min(prices) if prices else None
        for alert in product_alerts:
            stats["checked"] += 1
            alert.status = "watching" if alert.status == "unsupported" else alert.status
            alert.last_price, alert.last_checked_at = lowest, now
            if lowest is not None and lowest <= alert.target_price:
                alert.status, alert.triggered_at = "triggered", now
                stats["triggered"] += 1
                tokens = (await db.scalars(select(NotificationToken).where(NotificationToken.user_id == alert.user_id))).all()
                for token in tokens:
                    outcome = await push.send(
                        token.token, title="목표 가격에 도달했어요", body=f"{product.canonical_name[:60]} — 지금 {won(lowest)}",
                        data={"product_id": product.id}, sandbox=token.environment == "sandbox")
                    if outcome == "sent":
                        stats["pushed"] += 1
                    elif outcome == "invalid_token":
                        await db.delete(token)
    await db.commit()
    return stats


async def purge_expired(db: AsyncSession) -> int:
    """공급처별 보관 기한(retention_hours)이 지난 상품 데이터를 지운다. 사용자가 저장한 상품(관심·알림·비교)은 남긴다."""
    referenced = set((await db.scalars(select(Wishlist.product_id))).all())
    referenced |= set((await db.scalars(select(PriceAlert.product_id))).all())
    referenced |= set((await db.scalars(select(ComparisonItem.product_id))).all())
    now = datetime.now(UTC)
    removed = 0
    for provider in (await db.scalars(select(Provider))).all():
        retention = DataPolicy.from_dict(provider.data_policy).retention_hours
        cutoff = now - timedelta(hours=max(retention, 0))
        stale = (await db.scalars(select(ProductOffer).where(ProductOffer.provider_id == provider.id, ProductOffer.data_updated_at < cutoff))).all()
        for offer in stale:
            if offer.product_id in referenced:
                offer.raw = {}  # 저장한 상품은 참조에 필요한 최소 정보만 남긴다
                continue
            await db.delete(offer)
            removed += 1
    await db.flush()
    orphan_ids = (await db.scalars(select(Product.id).outerjoin(ProductOffer).where(ProductOffer.id.is_(None)))).all()
    if orphan_ids:
        await db.execute(delete(Product).where(Product.id.in_([i for i in orphan_ids if i not in referenced])))
    await db.execute(delete(ProviderSyncLog).where(ProviderSyncLog.created_at < now - timedelta(days=30)))
    await db.commit()
    return removed


async def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")
    log.info("worker 시작")
    while True:
        interval = 60
        try:
            async with session_factory()() as db:
                interval = int((await get_setting(db, "limits"))["price_check_interval_minutes"])
                log.info("가격 확인: %s", await run_price_check(db))
                log.info("만료 데이터 삭제: %s건", await purge_expired(db))
        except Exception:
            log.exception("worker 작업 실패")
        await asyncio.sleep(max(interval, 5) * 60)


if __name__ == "__main__":
    asyncio.run(main())
