import re
import time
from datetime import UTC, datetime
from typing import Annotated

from fastapi import APIRouter, Query, Request
from sqlalchemy import func, select

from .. import catalog, external_links, search_service
from ..deps import DB, DeviceId, OptionalUser, rate_limit
from ..errors import ApiError, not_found
from ..models import AffiliateClick, Category, PriceHistory, Product, ProductOffer, Search, UserPreference
from ..providers import registry
from ..providers.base import DataPolicy, ProviderError, SearchQuery
from ..schemas import (
    CategoryOut,
    ClickOut,
    OfferOut,
    PricePoint,
    ProductOut,
    SearchResponse,
    offer_out,
    product_out,
)

router = APIRouter(tags=["상품"], dependencies=[rate_limit("api", 120)])
Sort = Annotated[str, Query(pattern="^(relevance|price_asc|price_desc)$")]


def _category_out(c: Category, children: list[Category]) -> CategoryOut:
    return CategoryOut(id=c.id, parent_id=c.parent_id, slug=c.slug, name=c.name, icon=c.icon, search_keyword=c.search_keyword,
                       compare_attributes=c.compare_attributes or [], children=[_category_out(x, []) for x in children])


@router.get("/categories", response_model=list[CategoryOut], tags=["카테고리"], summary="전체 카테고리(트리)")
async def categories(db: DB):
    rows = (await db.scalars(select(Category).where(Category.is_active.is_(True)).order_by(Category.sort_order, Category.id))).all()
    return [_category_out(c, [x for x in rows if x.parent_id == c.id]) for c in rows if c.parent_id is None]


@router.get("/categories/{category_id}", response_model=CategoryOut, tags=["카테고리"])
async def category(category_id: int, db: DB):
    c = await db.get(Category, category_id)
    if c is None or not c.is_active:
        raise not_found("카테고리")
    children = (await db.scalars(select(Category).where(Category.parent_id == c.id, Category.is_active.is_(True)).order_by(Category.sort_order))).all()
    return _category_out(c, list(children))


async def _log_search(db, user, device, query: str, kind: str, count: int, filters: dict, latency_ms: int | None = None,
                      mode: str | None = None, error: str | None = None) -> None:
    if user is not None:
        prefs = await db.get(UserPreference, user.id)
        if prefs is not None and not prefs.save_history_enabled:
            user = None  # 기록 저장을 끈 사용자는 익명 통계로만 남긴다
            device = None
    db.add(Search(user_id=user.id if user else None, device_id=device, query=query[:500], kind=kind, filters=filters,
                  result_count=count, latency_ms=latency_ms, mode=mode, error=error))
    await db.commit()


async def _run_search(db, user, device, *, keyword: str, kind: str, sort: str, price_min, price_max, brand, provider,
                      free_shipping: bool, page: int, limit: int) -> SearchResponse:
    started = time.monotonic()
    result = await search_service.search(db, SearchQuery(keyword=keyword, limit=limit, page=page, sort=sort, price_min=price_min, price_max=price_max))
    products = [product_out(p) for p in result.products]
    # 실제 데이터가 있는 필터만 내려준다
    brands = sorted({p.brand for p in products if p.brand})
    providers = sorted({(o.provider_code, o.provider_name) for p in products for o in p.offers})
    shipping_known = any(o.shipping_fee is not None for p in products for o in p.offers)
    prices = [p.lowest_price for p in products if p.lowest_price is not None]
    filters = {
        "brands": brands, "providers": [{"code": c, "name": n} for c, n in providers], "free_shipping": shipping_known,
        "price": {"min": min(prices), "max": max(prices)} if prices else None,
        "sorts": ["relevance", "price_asc", "price_desc"],  # 인기순은 공급처가 판매량·리뷰 데이터를 주지 않아 제공하지 않음
    }
    if brand:
        products = [p for p in products if p.brand == brand]
    if provider:
        products = [p for p in products if any(o.provider_code == provider for o in p.offers)]
    if free_shipping:
        products = [p for p in products if any(o.shipping_fee is not None and o.shipping_fee == 0 for o in p.offers)]
    if sort == "price_asc":
        products.sort(key=lambda p: (p.lowest_price is None, p.lowest_price or 0))
    elif sort == "price_desc":
        products.sort(key=lambda p: (p.lowest_price is None, -(p.lowest_price or 0)))
    await _log_search(db, user, device, keyword, kind, len(products),
                      {"sort": sort, "price_min": price_min, "price_max": price_max, "brand": brand, "provider": provider, "free_shipping": free_shipping},
                      latency_ms=int((time.monotonic() - started) * 1000))
    return SearchResponse(query=keyword, total=len(products), page=page, products=products, providers=result.providers,
                          data_status=result.data_status, notice=result.notice, available_filters=filters)


@router.get("/products/search", response_model=SearchResponse, summary="상품 검색(공급처 통합)")
async def search_products(
    db: DB, user: OptionalUser, device: DeviceId,
    q: Annotated[str, Query(min_length=1, max_length=100)], sort: Sort = "relevance",
    price_min: Annotated[int | None, Query(ge=0)] = None, price_max: Annotated[int | None, Query(ge=0)] = None,
    brand: str | None = None, provider: str | None = None, free_shipping: bool = False,
    page: Annotated[int, Query(ge=1, le=20)] = 1, limit: Annotated[int, Query(ge=1, le=40)] = 20,
):
    keyword = re.sub(r"\s+", " ", q).strip()
    if not keyword:
        raise ApiError(422, "validation_error", "검색어를 입력해 주세요.")
    return await _run_search(db, user, device, keyword=keyword, kind="keyword", sort=sort, price_min=price_min, price_max=price_max,
                             brand=brand, provider=provider, free_shipping=free_shipping, page=page, limit=limit)


@router.get("/external-search", summary="API 로 연결되지 않은 쇼핑몰의 검색 페이지 링크(상품·가격은 가져오지 않음)")
async def external_search(q: Annotated[str, Query(min_length=1, max_length=100)]):
    keyword = re.sub(r"\s+", " ", q).strip()
    if not keyword:
        raise ApiError(422, "validation_error", "검색어를 입력해 주세요.")
    return {"query": keyword, "sites": external_links.links_for(keyword),
            "notice": "아래 쇼핑몰은 아직 가격을 불러올 수 없어 검색 화면으로 바로 연결해요. 제휴 링크가 아니에요."}


@router.get("/categories/{category_id}/products", response_model=SearchResponse, tags=["카테고리"], summary="카테고리 상품")
async def category_products(category_id: int, db: DB, user: OptionalUser, device: DeviceId, sort: Sort = "relevance",
                            page: Annotated[int, Query(ge=1, le=20)] = 1, limit: Annotated[int, Query(ge=1, le=40)] = 20):
    c = await db.get(Category, category_id)
    if c is None or not c.is_active:
        raise not_found("카테고리")
    keyword = c.search_keyword
    if not keyword:  # 대분류: 첫 번째 하위 카테고리의 검색어 사용
        child = await db.scalar(select(Category).where(Category.parent_id == c.id, Category.is_active.is_(True)).order_by(Category.sort_order).limit(1))
        keyword = child.search_keyword if child and child.search_keyword else c.name
    return await _run_search(db, user, device, keyword=keyword, kind="category", sort=sort, price_min=None, price_max=None,
                             brand=None, provider=None, free_shipping=False, page=page, limit=limit)


async def _product(db, product_id: int) -> Product:
    rows = await catalog.load_products(db, [product_id])
    if not rows:
        raise not_found("상품")
    return rows[0]


@router.get("/products/{product_id}", response_model=ProductOut, summary="상품 상세(판매처별 오퍼 포함)")
async def product_detail(product_id: int, db: DB):
    return product_out(await _product(db, product_id))


@router.get("/products/{product_id}/offers", response_model=list[OfferOut], summary="판매처별 가격")
async def product_offers(product_id: int, db: DB):
    return product_out(await _product(db, product_id)).offers


@router.get("/products/{product_id}/price-history", response_model=list[PricePoint], summary="가격 이력(공급처가 허용한 경우만)")
async def price_history(product_id: int, db: DB, days: Annotated[int, Query(ge=1, le=365)] = 90):
    product = await _product(db, product_id)
    allowed = [o.id for o in product.offers if DataPolicy.from_dict(o.provider.data_policy).price_history]
    if not allowed:
        return []
    rows = await db.execute(
        select(func.date_trunc("day", PriceHistory.recorded_at).label("d"), func.min(PriceHistory.price))
        .where(PriceHistory.offer_id.in_(allowed), PriceHistory.recorded_at >= func.now() - func.make_interval(0, 0, 0, days))
        .group_by("d").order_by("d"))
    return [PricePoint(recorded_at=d, price=p) for d, p in rows.all()]


@router.get("/offers/{offer_id}", response_model=OfferOut, summary="오퍼 상세")
async def offer_detail(offer_id: int, db: DB):
    offer = await db.get(ProductOffer, offer_id)
    if offer is None:
        raise not_found("판매처 정보")
    return offer_out(offer)


@router.post("/offers/{offer_id}/click", response_model=ClickOut, tags=["제휴"], summary="구매 페이지 이동(클릭 기록 + 링크 발급)")
async def offer_click(offer_id: int, db: DB, user: OptionalUser, device: DeviceId, request: Request):
    offer = await db.get(ProductOffer, offer_id)
    if offer is None:
        raise not_found("판매처 정보")
    policy = DataPolicy.from_dict(offer.provider.data_policy)
    url, is_affiliate = offer.product_url, policy.affiliate
    adapter = registry.get_adapter(offer.provider.code)
    if adapter is not None and policy.affiliate and adapter.configured:
        try:
            url = await adapter.generate_affiliate_link(offer.product_url) or offer.product_url
        except ProviderError:
            url = offer.product_url
    if not url.startswith("https://"):
        raise ApiError(409, "invalid_offer_url", "구매 페이지 주소를 확인할 수 없어요.")
    db.add(AffiliateClick(offer_id=offer.id, provider_id=offer.provider_id, user_id=user.id if user else None,
                          device_id=device, is_affiliate=is_affiliate, destination_url=url))
    await db.commit()
    disclosure = adapter.notes if (is_affiliate and adapter is not None) else None
    return ClickOut(url=url, is_affiliate=is_affiliate, disclosure=disclosure)


@router.post("/webhooks/affiliate/{provider}", status_code=202, tags=["제휴"], summary="제휴 전환 웹훅(공급처별 서명 검증 구현 전까지 비활성)")
async def affiliate_webhook(provider: str):
    # 쿠팡 파트너스는 웹훅이 아니라 리포트 API 로 실적을 제공한다. 서명 검증 방식이 확인된 공급처가 생기면 구현한다.
    raise ApiError(501, "not_implemented", f"{provider} 웹훅은 아직 지원하지 않아요.")


_ = (datetime, UTC)
