"""공급처 레지스트리. 한 공급처의 장애가 다른 공급처 검색을 막지 않도록 격리해서 호출한다."""
import asyncio
import logging
import time

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .. import cache
from ..config import get_settings
from ..models import Provider, ProviderSyncLog
from .adpick import AdpickProvider
from .base import DataPolicy, ProviderAdapter, ProviderError, ProviderNotConfigured, RawOffer, SearchQuery
from .coupang import CoupangPartnersProvider
from .mock import MockProvider

log = logging.getLogger("picko.providers")

_adapters: dict[str, ProviderAdapter] | None = None


def adapters() -> dict[str, ProviderAdapter]:
    global _adapters
    if _adapters is None:
        items: list[ProviderAdapter] = [CoupangPartnersProvider(), AdpickProvider()]
        if get_settings().mock_allowed:
            items.append(MockProvider())
        _adapters = {a.code: a for a in items}
    return _adapters


def reset_adapters() -> None:
    global _adapters
    _adapters = None


def get_adapter(code: str) -> ProviderAdapter | None:
    return adapters().get(code)


async def sync_provider_rows(db: AsyncSession) -> None:
    """코드에 정의된 공급처를 providers 테이블에 반영(최초 1회 기본 정책 저장, 이후 DB 값 우선)."""
    existing = {p.code: p for p in (await db.scalars(select(Provider))).all()}
    for code, adapter in adapters().items():
        if code not in existing:
            db.add(Provider(code=code, name=adapter.name, data_policy=adapter.default_policy.to_dict(), notes=adapter.notes))
    # Mock 이 허용되지 않는 환경에서는 과거에 만들어진 mock 행을 꺼 둔다
    if "mock" in existing and "mock" not in adapters():
        existing["mock"].is_enabled = False
    await db.commit()


async def active_providers(db: AsyncSession) -> list[tuple[Provider, ProviderAdapter]]:
    rows = (await db.scalars(select(Provider).where(Provider.is_enabled.is_(True)))).all()
    return [(row, adapters()[row.code]) for row in rows if row.code in adapters() and adapters()[row.code].configured]


class SearchOutcome:
    def __init__(self) -> None:
        self.offers: list[RawOffer] = []
        self.searched: list[str] = []        # 실제로 응답한 공급처 code
        self.failed: dict[str, str] = {}     # code -> 오류 메시지
        self.policies: dict[str, DataPolicy] = {}
        self.providers: dict[str, Provider] = {}
        self.fresh = False                   # 이번 요청에서 공급처를 실제로 호출했는가(전부 캐시면 False)
        self.cache_seconds = 0               # 응답한 공급처들의 캐시 허용 시간 중 가장 짧은 값


async def search_all(db: AsyncSession, query: SearchQuery) -> SearchOutcome:
    outcome = SearchOutcome()
    targets = await active_providers(db)

    async def run(row: Provider, adapter: ProviderAdapter):
        policy = DataPolicy.from_dict(row.data_policy)
        outcome.policies[row.code] = policy
        outcome.providers[row.code] = row
        cache_key = f"search:{row.code}:{query.keyword}:{query.limit}:{query.page}:{query.sort}:{query.price_min}:{query.price_max}:{query.breadth}"
        if policy.cache_seconds > 0:
            cached = await cache.get_pickle(cache_key)
            if cached is not None:
                return row, cached, None, None, 0
        for limit, window in ((policy.rate_limit_per_minute, 60), (policy.rate_limit_per_hour, 3600), (policy.rate_limit_per_day, 86400)):
            if limit > 0 and await cache.incr_window(f"provider:{row.code}:{window}", window) > limit:
                return row, None, "공급처 호출 한도 보호를 위해 잠시 검색을 쉬고 있습니다.", 429, 0
        started = time.monotonic()
        try:
            offers = await asyncio.wait_for(adapter.search_products(query), timeout=10)
            if policy.cache_seconds > 0:
                await cache.set_pickle(cache_key, offers, policy.cache_seconds)
            return row, offers, None, None, max(1, int((time.monotonic() - started) * 1000))
        except ProviderNotConfigured as exc:
            return row, None, str(exc), None, 0
        except ProviderError as exc:
            return row, None, str(exc), exc.http_status, int((time.monotonic() - started) * 1000)
        except TimeoutError:
            return row, None, "응답 시간 초과", None, int((time.monotonic() - started) * 1000)
        except Exception as exc:  # 어댑터 버그가 전체 검색을 죽이지 않게
            log.exception("provider %s crashed", row.code)
            return row, None, f"내부 오류: {exc.__class__.__name__}", None, int((time.monotonic() - started) * 1000)

    for row, offers, error, http_status, latency in await asyncio.gather(*(run(r, a) for r, a in targets)):
        if offers is not None:
            outcome.offers.extend(offers)
            outcome.searched.append(row.code)
            seconds = outcome.policies[row.code].cache_seconds
            outcome.cache_seconds = seconds if len(outcome.searched) == 1 else min(outcome.cache_seconds, seconds)
            outcome.fresh = outcome.fresh or bool(latency)
            if latency:  # 캐시 적중은 로그를 남기지 않는다
                db.add(ProviderSyncLog(provider_id=row.id, operation="search", status="ok", latency_ms=latency, result_count=len(offers)))
        else:
            outcome.failed[row.code] = error or "알 수 없는 오류"
            db.add(ProviderSyncLog(provider_id=row.id, operation="search", status="error", http_status=http_status, latency_ms=latency, error=error))
    return outcome
