"""공급처 통합 검색 → 저장 → 중복 제거. 키워드 검색과 AI 검색이 함께 쓴다."""
from dataclasses import dataclass, field

from sqlalchemy.ext.asyncio import AsyncSession

from . import catalog
from .models import Product
from .providers import registry
from .providers.base import SearchQuery
from .schemas import ProviderStatus

NO_PROVIDER_NOTICE = "아직 연결된 상품 데이터 공급처가 없어 실제 상품을 검색할 수 없어요. 공급처 API 승인 후 이용할 수 있어요."
ALL_FAILED_NOTICE = "상품 데이터 공급처가 응답하지 않아요. 잠시 후 다시 시도해 주세요."


@dataclass
class SearchResult:
    products: list[Product] = field(default_factory=list)
    providers: list[ProviderStatus] = field(default_factory=list)
    data_status: str = "ok"  # ok | partial | no_provider | all_failed
    notice: str | None = None
    has_mock: bool = False


async def search(db: AsyncSession, query: SearchQuery) -> SearchResult:
    result = SearchResult()
    if not await registry.active_providers(db):
        result.data_status, result.notice = "no_provider", NO_PROVIDER_NOTICE
        return result
    outcome = await registry.search_all(db, query)
    for code in outcome.searched:
        policy, row = outcome.policies[code], outcome.providers[code]
        result.providers.append(ProviderStatus(code=code, name=row.name, status="ok", attribution=policy.attribution, is_affiliate=policy.affiliate))
    for code, message in outcome.failed.items():
        row = outcome.providers[code]
        result.providers.append(ProviderStatus(code=code, name=row.name, status="failed", message=message))
    result.products = await catalog.upsert_offers(db, outcome.offers, outcome.providers, outcome.policies)
    result.has_mock = any(p.is_mock for p in result.products)
    if not outcome.searched:
        result.data_status, result.notice = "all_failed", ALL_FAILED_NOTICE
    elif outcome.failed:
        result.data_status = "partial"
        names = ", ".join(outcome.providers[c].name for c in outcome.failed)
        result.notice = f"일부 공급처({names})가 응답하지 않아 나머지 결과만 보여드려요."
    if result.has_mock:
        result.notice = "개발용 샘플 데이터예요. 실제 상품·가격이 아니에요."
    return result
