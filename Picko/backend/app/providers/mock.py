"""개발 전용 샘플 공급처.

- ENVIRONMENT=production 에서는 registry 가 절대 로드하지 않는다.
- 모든 항목은 is_mock=True 로 표시되고 상품명 앞에 "[샘플]" 이 붙는다. 앱은 이를 '샘플 데이터'로 표시한다.
- 실제 판매 상품·가격이 아니다. 화면 개발과 자동 테스트에만 쓴다.
"""
from datetime import UTC, datetime
from decimal import Decimal

from ..config import get_settings
from .base import DataPolicy, ProviderAdapter, RawOffer, SearchQuery

# (id, 상품명, 브랜드, 모델, 가격, 판매처, 카테고리 경로, 무료배송 여부)
_CATALOG = [
    ("m-1001", "샘플전자 에어팟형 무선 이어폰 SE-100 화이트", "샘플전자", "SE-100", 59000, "샘플몰A", ["디지털/가전", "음향가전", "이어폰"], True),
    ("m-1002", "샘플전자 무선 이어폰 SE-100 블랙", "샘플전자", "SE-100", 61900, "샘플몰B", ["디지털/가전", "음향가전", "이어폰"], False),
    ("m-1003", "데모사운드 노이즈캔슬링 무선 이어폰 DS-NC7", "데모사운드", "DS-NC7", 129000, "샘플몰A", ["디지털/가전", "음향가전", "이어폰"], True),
    ("m-1004", "데모사운드 프리미엄 무선 이어폰 DS-PRO9", "데모사운드", "DS-PRO9", 249000, "샘플몰C", ["디지털/가전", "음향가전", "이어폰"], True),
    ("m-1005", "테스트오디오 오픈형 블루투스 이어폰 TA-OPEN2", "테스트오디오", "TA-OPEN2", 34900, "샘플몰B", ["디지털/가전", "음향가전", "이어폰"], None),
    ("m-1006", "무선 이어폰 실리콘 케이스 (샘플)", None, None, 6900, "샘플몰C", ["디지털/가전", "음향가전", "이어폰액세서리"], None),
    ("m-2001", "샘플가전 로봇청소기 RC-500 물걸레 겸용", "샘플가전", "RC-500", 329000, "샘플몰A", ["디지털/가전", "생활가전", "로봇청소기"], True),
    ("m-2002", "샘플가전 로봇청소기 RC-500", "샘플가전", "RC-500", 318000, "샘플몰B", ["디지털/가전", "생활가전", "로봇청소기"], True),
    ("m-2003", "데모홈 로봇청소기 DH-MOP3 자동 먼지비움", "데모홈", "DH-MOP3", 549000, "샘플몰C", ["디지털/가전", "생활가전", "로봇청소기"], True),
    ("m-3001", "샘플웨어 린넨 반팔 셔츠 여름용", "샘플웨어", None, 29900, "샘플몰A", ["패션의류", "남성의류", "셔츠"], None),
    ("m-3002", "샘플웨어 쿨링 반팔 티셔츠 3종 세트", "샘플웨어", None, 19900, "샘플몰B", ["패션의류", "남성의류", "티셔츠"], False),
    ("m-4001", "데모리빙 자취 필수 생활용품 세트", "데모리빙", None, 24900, "샘플몰A", ["생활/건강", "생활용품", "생활잡화"], True),
]


class MockProvider(ProviderAdapter):
    code = "mock"
    name = "샘플 데이터(개발용)"
    default_policy = DataPolicy(
        retention_hours=24 * 365, cache_seconds=0, price_tracking=True, price_history=True,
        image_use="none", ai_analysis=True, affiliate=False, attribution="개발용 샘플 데이터 — 실제 상품이 아닙니다",
    )
    notes = "개발 환경 전용. 실제 상품·가격이 아닙니다."
    # 테스트에서 가격 변동을 흉내 낼 때 사용
    price_overrides: dict[str, int] = {}

    @property
    def configured(self) -> bool:
        return get_settings().mock_allowed

    async def search_products(self, query: SearchQuery) -> list[RawOffer]:
        tokens = [t for t in query.keyword.lower().split() if t]
        rows = [r for r in _CATALOG if all(t in r[1].lower() or any(t in c.lower() for c in r[6]) for t in tokens)]
        if not rows:  # 토큰 일부만 맞아도 보여 준다
            rows = [r for r in _CATALOG if any(t in r[1].lower() for t in tokens)]
        offers = self.normalize_response({"items": rows})
        if query.price_min is not None:
            offers = [o for o in offers if o.price is not None and o.price >= query.price_min]
        if query.price_max is not None:
            offers = [o for o in offers if o.price is not None and o.price <= query.price_max]
        if query.sort == "price_asc":
            offers.sort(key=lambda o: o.price or 0)
        elif query.sort == "price_desc":
            offers.sort(key=lambda o: o.price or 0, reverse=True)
        start = (max(query.page, 1) - 1) * query.limit
        return offers[start:start + query.limit]

    def normalize_response(self, payload: dict) -> list[RawOffer]:
        now = datetime.now(UTC)
        offers = []
        for ext_id, title, brand, model, price, seller, cats, free in payload.get("items", []):
            price = self.price_overrides.get(ext_id, price)
            offers.append(RawOffer(
                provider_code=self.code, external_id=ext_id, title=f"[샘플] {title}",
                product_url=f"https://example.com/sample/{ext_id}", price=Decimal(price), image_url=None,
                seller_name=seller, brand=brand, model_number=model, category_path=list(cats),
                shipping_fee=Decimal(0) if free is True else (Decimal(3000) if free is False else None),
                availability="in_stock", is_mock=True, fetched_at=now,
                raw={"id": ext_id, "title": title, "price": price},
            ))
        return offers
