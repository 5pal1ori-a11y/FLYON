"""상품 데이터 공급처 Adapter 공통 인터페이스.

모든 공급처는 ProviderAdapter 를 구현한다. 앱(클라이언트)은 공급처 API 를 직접 호출하지 않고,
항상 이 서버를 거친다. 공급처별 데이터 이용 권한은 DataPolicy 로 코드/DB 설정에서 구분한다.
"""
from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import asdict, dataclass, field
from datetime import datetime
from decimal import Decimal


@dataclass
class DataPolicy:
    """공급처 약관이 허용하는 데이터 사용 범위.

    기본값은 모두 '가장 보수적인 값'이다. 약관·공급처 답변으로 허용이 확인된 항목만 켠다.
    DB(providers.data_policy)에 저장되며 관리자 페이지에서 수정할 수 있다.
    """
    # 검색 결과를 서버 DB에 보관해도 되는 최대 시간(시간 단위). 0 = 참조용 식별자 외 보관 금지
    retention_hours: int = 24
    # 같은 검색어 응답을 캐시해도 되는 시간(초)
    cache_seconds: int = 300
    # 가격을 주기적으로 다시 조회해 추적(알림)해도 되는가
    price_tracking: bool = False
    # 가격 이력(price_history)을 저장해도 되는가
    price_history: bool = False
    # 이미지: "hotlink"(공급처 URL 그대로 표시) | "none"(표시 금지). 서버 복제 저장은 지원하지 않는다
    image_use: str = "hotlink"
    # 상품 정보를 LLM 에 보내 요약·분석해도 되는가
    ai_analysis: bool = False
    # 제휴(수수료) 링크인가 — 앱에서 경제적 이해관계를 표시한다
    affiliate: bool = False
    # 사용자에게 보여줄 출처 표기
    attribution: str = ""
    # 호출 한도(문서 기준). 0 = 미확인
    rate_limit_per_minute: int = 0
    rate_limit_per_hour: int = 0
    rate_limit_per_day: int = 0

    def to_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def from_dict(cls, data: dict | None) -> DataPolicy:
        known = {k: v for k, v in (data or {}).items() if k in cls.__dataclass_fields__}
        return cls(**known)


@dataclass
class RawOffer:
    """공급처 응답을 정규화한 오퍼 1건. 확인되지 않은 값은 None 으로 둔다(추측 금지)."""
    provider_code: str
    external_id: str
    title: str
    product_url: str
    price: Decimal | None
    image_url: str | None = None
    seller_name: str | None = None
    brand: str | None = None
    maker: str | None = None
    category_path: list[str] = field(default_factory=list)
    shipping_fee: Decimal | None = None  # None = 정보 없음, 0 = 무료배송
    discount_price: Decimal | None = None
    barcode: str | None = None
    model_number: str | None = None
    option_data: dict = field(default_factory=dict)
    availability: str = "unknown"  # in_stock | out_of_stock | unknown
    # 공급처가 '가격비교 카탈로그'로 묶어 준 상품인지(같은 상품임이 공급처에 의해 보장됨)
    is_catalog: bool = False
    is_mock: bool = False
    fetched_at: datetime | None = None
    raw: dict = field(default_factory=dict)


@dataclass
class SearchQuery:
    keyword: str
    limit: int = 20
    page: int = 1
    sort: str = "relevance"  # relevance | price_asc | price_desc | recent
    price_min: int | None = None
    price_max: int | None = None
    # full = 평소 검색, narrow = 호출 수를 아끼는 검색(장바구니처럼 여러 상품을 잇달아 찾을 때)
    breadth: str = "full"


@dataclass
class HealthStatus:
    status: str  # ok | not_configured | error
    detail: str = ""


class ProviderError(Exception):
    def __init__(self, message: str, *, http_status: int | None = None):
        super().__init__(message)
        self.http_status = http_status


class ProviderNotConfigured(ProviderError):
    pass


class ProviderAdapter(ABC):
    code: str
    name: str
    default_policy: DataPolicy
    notes: str = ""

    @property
    @abstractmethod
    def configured(self) -> bool:
        """API 키 등 호출에 필요한 설정이 갖춰졌는가."""

    @abstractmethod
    async def search_products(self, query: SearchQuery) -> list[RawOffer]: ...

    async def get_product(self, external_id: str, *, hint_title: str | None = None) -> RawOffer | None:
        """단건 조회. 단건 조회 API 가 없는 공급처는 hint_title 로 재검색해 같은 ID 를 찾는다."""
        return await self.get_offer(external_id, hint_title=hint_title)

    async def get_offer(self, external_id: str, *, hint_title: str | None = None) -> RawOffer | None:
        if not hint_title:
            return None
        for offer in await self.search_products(SearchQuery(keyword=hint_title, limit=30)):
            if offer.external_id == external_id:
                return offer
        return None

    @abstractmethod
    def normalize_response(self, payload: dict) -> list[RawOffer]: ...

    async def generate_affiliate_link(self, product_url: str) -> str | None:
        """제휴 링크를 만들 수 없으면 None(일반 상품 페이지로 연결)."""
        return None

    async def check_health(self) -> HealthStatus:
        if not self.configured:
            return HealthStatus("not_configured", "API 키가 설정되지 않았습니다.")
        try:
            await self.search_products(SearchQuery(keyword="이어폰", limit=1))
            return HealthStatus("ok")
        except ProviderError as exc:
            return HealthStatus("error", str(exc))
