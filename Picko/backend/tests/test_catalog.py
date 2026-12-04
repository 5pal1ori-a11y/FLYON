from datetime import UTC, datetime, timedelta
from decimal import Decimal

import httpx
import respx
from sqlalchemy import func, select, update

from app import worker
from app.catalog import extract_model_number, match_key_for
from app.config import get_settings
from app.models import AffiliateClick, PriceHistory, Product, ProductOffer, Provider, Search
from app.providers import registry
from app.providers.base import ProviderAdapter, ProviderError, RawOffer, SearchQuery
from app.providers.coupang import CoupangPartnersProvider, sign
from app.providers.mock import MockProvider
from tests.conftest import search_ids

API = "/api/v1"


async def test_categories_come_from_db(client, admin_auth):
    tree = (await client.get(f"{API}/categories")).json()
    assert len(tree) == 13 and tree[0]["name"] == "디지털·전자제품" and tree[0]["children"]
    created = await client.post(f"{API}/admin/categories", headers=admin_auth, json={"slug": "new-cat", "name": "새 카테고리", "sort_order": 99})
    assert created.status_code == 201
    assert any(c["slug"] == "new-cat" for c in (await client.get(f"{API}/categories")).json())


async def test_search_returns_only_provider_data_and_dedupes(client):
    resp = await client.get(f"{API}/products/search", params={"q": "무선 이어폰"})
    body = resp.json()
    assert body["data_status"] == "ok" and "샘플" in body["notice"]
    products = body["products"]
    assert all(p["is_mock"] and p["name"].startswith("[샘플]") for p in products)  # Mock 은 항상 표시됨
    se100 = [p for p in products if p["model_number"] == "SE-100"]
    assert len(se100) == 1 and se100[0]["offer_count"] == 2  # 같은 브랜드+모델 → 한 상품, 판매처 2곳
    assert float(se100[0]["lowest_price"]) == 59000 and float(se100[0]["highest_price"]) == 61900
    sellers = {o["seller_name"] for o in se100[0]["offers"]}
    assert sellers == {"샘플몰A", "샘플몰B"}
    no_shipping_info = [o for p in products for o in p["offers"] if o["shipping_fee"] is None]
    assert no_shipping_info, "배송비 미확인은 null 로 내려가야 한다"
    assert all(o["data_updated_at"] for p in products for o in p["offers"])


async def test_search_twice_does_not_duplicate_rows(client, db):
    await search_ids(client)
    await search_ids(client)
    assert await db.scalar(select(func.count()).select_from(Product).where(Product.model_number == "SE-100")) == 1
    assert await db.scalar(select(func.count()).select_from(ProductOffer)) == 5


async def test_uncertain_products_are_not_merged():
    a = RawOffer(provider_code="x", external_id="1", title="린넨 반팔 셔츠 여름용", product_url="https://a", price=Decimal(1), brand="샘플웨어")
    b = RawOffer(provider_code="x", external_id="2", title="린넨 반팔 셔츠 여름용", product_url="https://b", price=Decimal(1), brand="샘플웨어")
    assert match_key_for(a)[0] != match_key_for(b)[0]  # 모델번호가 없으면 이름이 같아도 합치지 않는다
    c = RawOffer(provider_code="x", external_id="3", title="무선 이어폰 SE-100", product_url="https://c", price=Decimal(1))
    assert match_key_for(c)[0].startswith("offer:")  # 브랜드를 모르면 합치지 않는다
    g1 = RawOffer(provider_code="x", external_id="4", title="A", product_url="https://d", price=None, barcode="8801234567893")
    g2 = RawOffer(provider_code="y", external_id="9", title="B", product_url="https://e", price=None, barcode="8801234567893")
    assert match_key_for(g1)[0] == match_key_for(g2)[0] == "gtin:8801234567893"
    assert extract_model_number("물티슈 100매 10팩 캡형") is None and extract_model_number("에어팟 프로 2세대 256GB") is None


async def test_search_filters_and_sort(client):
    asc = (await client.get(f"{API}/products/search", params={"q": "이어폰", "sort": "price_asc"})).json()["products"]
    prices = [float(p["lowest_price"]) for p in asc]
    assert prices == sorted(prices) and len(prices) >= 4
    capped = (await client.get(f"{API}/products/search", params={"q": "이어폰", "price_max": 100000})).json()["products"]
    assert capped and all(float(p["lowest_price"]) <= 100000 for p in capped)
    body = (await client.get(f"{API}/products/search", params={"q": "이어폰", "brand": "데모사운드"})).json()
    assert body["products"] and all(p["brand"] == "데모사운드" for p in body["products"])
    assert "데모사운드" in body["available_filters"]["brands"] and "popular" not in body["available_filters"]["sorts"]
    assert (await client.get(f"{API}/products/search", params={"q": " "})).status_code == 422
    assert (await client.get(f"{API}/products/search", params={"q": "이어폰", "sort": "popular"})).status_code == 422


async def test_no_provider_means_no_products_not_fake_ones(client, admin_auth):
    providers = (await client.get(f"{API}/admin/providers", headers=admin_auth)).json()
    mock = next(p for p in providers if p["code"] == "mock")
    coupang = next(p for p in providers if p["code"] == "coupang_partners")
    assert coupang["configured"] is False  # 키가 없으면 '연결 대기'
    await client.patch(f"{API}/admin/providers/{mock['id']}", headers=admin_auth, json={"is_enabled": False})
    body = (await client.get(f"{API}/products/search", params={"q": "무선 이어폰"})).json()
    assert body["data_status"] == "no_provider" and body["products"] == [] and "공급처" in body["notice"]
    ai = (await client.post(f"{API}/ai/search", json={"query": "10만 원 이하 무선 이어폰 추천해 줘"})).json()
    assert ai["data_status"] == "no_provider" and ai["products"] == []
    assert (await client.get(f"{API}/config")).json()["product_data"] == "pending"


async def test_mock_provider_never_loads_in_production(monkeypatch):
    monkeypatch.setenv("ENVIRONMENT", "production")
    get_settings.cache_clear()
    registry.reset_adapters()
    try:
        assert get_settings().enable_mock_provider is True and get_settings().mock_allowed is False
        assert "mock" not in registry.adapters()
        assert MockProvider().configured is False
    finally:
        monkeypatch.undo()
        get_settings.cache_clear()
        registry.reset_adapters()


class _Broken(ProviderAdapter):
    code, name = "broken", "장애 공급처"
    from app.providers.base import DataPolicy as _P
    default_policy = _P(cache_seconds=0)
    configured = True

    async def search_products(self, query: SearchQuery):
        raise ProviderError("502 Bad Gateway", http_status=502)

    def normalize_response(self, payload):
        return []


async def test_one_provider_failure_does_not_break_search(client, db):
    registry.adapters()["broken"] = _Broken()
    await registry.sync_provider_rows(db)
    body = (await client.get(f"{API}/products/search", params={"q": "무선 이어폰"})).json()
    assert body["data_status"] == "partial" and len(body["products"]) >= 3
    statuses = {p["code"]: p["status"] for p in body["providers"]}
    assert statuses == {"mock": "ok", "broken": "failed"}
    mock_id = (await db.scalar(select(Provider).where(Provider.code == "mock"))).id
    await db.execute(update(Provider).where(Provider.id == mock_id).values(is_enabled=False))
    await db.commit()
    body = (await client.get(f"{API}/products/search", params={"q": "무선 이어폰"})).json()
    assert body["data_status"] == "all_failed" and body["products"] == []


async def test_product_detail_offers_and_click(client, db):
    product = next(p for p in await search_ids(client) if p["model_number"] == "SE-100")
    detail = (await client.get(f"{API}/products/{product['id']}")).json()
    assert detail["offer_count"] == 2 and detail["best_offer_id"] == detail["offers"][0]["id"]
    offers = (await client.get(f"{API}/products/{product['id']}/offers")).json()
    assert [float(o["effective_price"]) for o in offers] == [59000, 61900]
    assert (await client.get(f"{API}/products/999999")).status_code == 404
    click = await client.post(f"{API}/offers/{offers[0]['id']}/click")
    assert click.status_code == 200 and click.json()["url"].startswith("https://") and click.json()["is_affiliate"] is False
    assert await db.scalar(select(func.count()).select_from(AffiliateClick)) == 1
    assert (await client.post(f"{API}/offers/999999/click")).status_code == 404


async def test_search_history_saved_for_user_and_respects_opt_out(client, auth, db):
    await client.get(f"{API}/products/search", params={"q": "로봇청소기"}, headers=auth)
    history = (await client.get(f"{API}/users/searches", headers=auth)).json()
    assert [h["query"] for h in history] == ["로봇청소기"]
    await client.patch(f"{API}/users/preferences", headers=auth, json={"save_history_enabled": False})
    await client.get(f"{API}/products/search", params={"q": "이어폰"}, headers=auth)
    assert len((await client.get(f"{API}/users/searches", headers=auth)).json()) == 1
    assert (await client.delete(f"{API}/users/searches", headers=auth)).status_code == 204
    assert (await client.get(f"{API}/users/searches", headers=auth)).json() == []
    assert await db.scalar(select(func.count()).select_from(Search)) == 1  # 익명 통계 1건만 남음


async def test_purge_respects_retention_and_keeps_saved_products(client, auth, db):
    products = await search_ids(client)
    await client.post(f"{API}/wishlists", headers=auth, json={"product_id": products[0]["id"]})
    mock = await db.scalar(select(Provider).where(Provider.code == "mock"))
    mock.data_policy = {**mock.data_policy, "retention_hours": 1}
    await db.execute(update(ProductOffer).values(data_updated_at=datetime.now(UTC) - timedelta(hours=3)))
    await db.commit()
    removed = await worker.purge_expired(db)
    assert removed >= 2
    remaining = (await db.scalars(select(Product.id))).all()
    assert remaining == [products[0]["id"]]  # 관심 상품만 남는다
    assert await db.scalar(select(func.count()).select_from(PriceHistory)) >= 0


# ── 쿠팡 파트너스 어댑터 ───────────────────────────────────────────────
def test_coupang_signature_format():
    now = datetime(2025, 1, 5, 15, 30, 22, tzinfo=UTC)
    header = sign("GET", "/v2/providers/affiliate_open_api/apis/openapi/v1/products/search", "keyword=a&limit=10", "AK", "SK", now)
    assert header.startswith("CEA algorithm=HmacSHA256, access-key=AK, signed-date=250105T153022Z, signature=")
    assert len(header.rsplit("=", 1)[1]) == 64
    assert header == sign("GET", "/v2/providers/affiliate_open_api/apis/openapi/v1/products/search", "keyword=a&limit=10", "AK", "SK", now)


@respx.mock
async def test_coupang_search_normalizes_and_handles_errors(monkeypatch):
    monkeypatch.setenv("COUPANG_ACCESS_KEY", "AK")
    monkeypatch.setenv("COUPANG_SECRET_KEY", "SK")
    get_settings.cache_clear()
    try:
        provider = CoupangPartnersProvider()
        assert provider.configured
        route = respx.get(url__startswith="https://api-gateway.coupang.com/v2/providers/affiliate_open_api/apis/openapi/v1/products/search").mock(
            return_value=httpx.Response(200, json={"rCode": "0", "rMessage": "", "data": {"landingUrl": "https://link.coupang.com/x", "productData": [
                {"productId": 123, "productName": "테스트 무선 이어폰", "productPrice": 45900, "productImage": "https://img/1.jpg",
                 "productUrl": "https://link.coupang.com/re/abc", "isRocket": True, "isFreeShipping": True, "rank": 1, "keyword": "무선 이어폰"},
                {"productId": 124, "productName": "가격 없는 상품", "productPrice": 0, "productImage": "", "productUrl": "https://link.coupang.com/re/def"},
                {"productId": 125, "productName": "", "productUrl": "https://link.coupang.com/re/x"},
            ]}}))
        offers = await provider.search_products(SearchQuery(keyword="무선 이어폰", limit=30))
        assert route.called and "limit=10" in str(route.calls[0].request.url)  # 최대 10건
        assert route.calls[0].request.headers["Authorization"].startswith("CEA algorithm=HmacSHA256, access-key=AK")
        assert [o.external_id for o in offers] == ["123", "124"]
        assert offers[0].price == Decimal(45900) and offers[0].shipping_fee == 0 and offers[0].option_data == {"rocket": True}
        assert offers[1].price is None and offers[1].shipping_fee is None  # 0원·누락은 '확인 불가'
        route.mock(return_value=httpx.Response(429))
        try:
            await provider.search_products(SearchQuery(keyword="x"))
            raise AssertionError("429 는 ProviderError 여야 한다")
        except ProviderError as exc:
            assert exc.http_status == 429
        route.mock(return_value=httpx.Response(200, json={"rCode": "400", "rMessage": "invalid"}))
        try:
            await provider.search_products(SearchQuery(keyword="x"))
            raise AssertionError
        except ProviderError:
            pass
    finally:
        monkeypatch.undo()
        get_settings.cache_clear()


@respx.mock
async def test_adpick_searches_each_mall_and_normalizes(monkeypatch):
    from app.providers.adpick import AdpickProvider

    monkeypatch.setenv("ADPICK_KEY", "TESTKEY")
    monkeypatch.setenv("ADPICK_MALLS", "11번가,SSG,이마트몰,없는몰")
    get_settings.cache_clear()
    try:
        provider = AdpickProvider()
        assert provider.configured
        respx.get("https://biz.adpick.co.kr/api/TESTKEY/malls").mock(return_value=httpx.Response(200, json={"success": True, "data": [
            {"cp_code": "m11", "name": "11번가"}, {"cp_code": "mssg", "name": "SSG"}, {"cp_code": "memart", "name": "이마트몰"}, {"cp_code": "mtrip", "name": "여행사"}]}))

        def answer(request):
            q, mall = request.url.params["q"], request.url.params["cp_code"]
            if mall == "memart":
                return httpx.Response(400, json={"status": "error", "error_code": "MALL_SEARCH_UNSUPPORTED"})
            if q == "무선이어폰":  # 한글 두 단어는 붙여서 찾는다
                return httpx.Response(200, json={"success": True, "data": []})
            assert q == "이어폰"
            name = "11번가" if mall == "m11" else "SSG"
            return httpx.Response(200, json={"success": True, "data": [
                {"title": f"{name} 무선 이어폰 A &amp; B", "price": "18990", "photo": "https://cdn.example/a.webp", "cp_code": mall, "cp_name": name, "commissionlink": "https://biz.adpick.co.kr/r1"},
                {"title": f"{name} 유선 이어폰", "price": "0", "photo": "", "cp_code": mall, "cp_name": name, "commissionlink": "https://biz.adpick.co.kr/r2"},
                {"title": "링크 없는 상품", "price": "100", "cp_code": mall, "cp_name": name, "commissionlink": ""}]})

        search = respx.get("https://biz.adpick.co.kr/api/TESTKEY/search").mock(side_effect=answer)
        offers = await provider.search_products(SearchQuery(keyword="무선 이어폰", limit=30))
        # 설정한 몰만 찾고, 긴 검색어가 0건이면 핵심 단어로 다시 찾는다
        assert {c.request.url.params["cp_code"] for c in search.calls} == {"m11", "mssg", "memart"}
        assert [c.request.url.params["q"] for c in search.calls].count("이어폰") == 2  # 검색을 지원하지 않는 몰은 다시 부르지 않는다
        assert [o.title for o in offers[:2]] == ["11번가 무선 이어폰 A & B", "SSG 무선 이어폰 A & B"]  # 원래 단어가 든 상품이 앞
        assert {o.seller_name for o in offers} == {"11번가", "SSG"} and len(offers) == 4
        assert offers[0].price == Decimal(18990) and offers[0].image_url == "https://cdn.example/a.webp" and offers[0].shipping_fee is None
        assert offers[2].price is None and offers[2].image_url is None  # 0원·누락은 '확인 불가'
        again = await provider.search_products(SearchQuery(keyword="무선 이어폰", limit=30))
        assert [o.external_id for o in again] == [o.external_id for o in offers]  # 다시 검색해도 같은 식별자
        cheap = await provider.search_products(SearchQuery(keyword="이어폰", limit=30, price_max=10000))
        assert cheap == []

        search.mock(return_value=httpx.Response(500, text="oops"))
        try:
            await provider.search_products(SearchQuery(keyword="x"))
            raise AssertionError("모든 몰이 실패하면 ProviderError 여야 한다")
        except ProviderError as exc:
            assert "TESTKEY" not in str(exc)  # 키가 오류 메시지에 남지 않는다
        # 배포 환경: 키 없이 Worker 를 거쳐 부른다
        monkeypatch.delenv("ADPICK_KEY")
        monkeypatch.setenv("ADPICK_PROXY_URL", "https://worker.example/__adpick")
        monkeypatch.setenv("ADPICK_PROXY_TOKEN", "TOKEN")
        get_settings.cache_clear()
        via = respx.get("https://worker.example/__adpick/malls").mock(return_value=httpx.Response(200, json={"success": True, "data": []}))
        proxied = AdpickProvider()
        assert proxied.configured and await proxied.search_products(SearchQuery(keyword="이어폰")) == []
        assert via.calls[0].request.headers["X-Picko-Proxy"] == "TOKEN"
    finally:
        get_settings.cache_clear()


def test_adpick_routes_queries_to_matching_malls():
    """검색어 종류에 따라 부를 몰이 달라진다. 식품은 식품몰, 가전은 가전몰."""
    from app.providers.adpick import ROUTES, route_for

    expected = {
        "신라면": "food", "두부": "food", "쌀 10kg": "food", "아이스크림": "food", "닭가슴살 1kg": "food", "생수 2L": "food", "김": "food",
        "김치냉장고": "electronics", "커피머신": "electronics", "무선 청소기": "electronics", "면도기": "electronics",
        "수분크림": "beauty", "소설": "book", "사무용 의자": "home", "강아지 장난감": "general",
    }
    assert {q: route_for(q) for q in expected} == expected
    assert "#풀무원" in ROUTES["food"] and "하이마트 쇼핑몰" in ROUTES["electronics"]
    assert all(len(names) <= 4 for names in ROUTES.values())  # 검색 한 번에 4곳까지만(호출 한도)


@respx.mock
async def test_adpick_food_query_calls_food_malls(monkeypatch):
    from app.providers.adpick import AdpickProvider

    monkeypatch.setenv("ADPICK_KEY", "TESTKEY")
    monkeypatch.setenv("ADPICK_MALLS", "")
    get_settings.cache_clear()
    try:
        names = ["11번가", "SSG", "GS SHOP", "#풀무원", "하이마트 쇼핑몰", "롯데홈쇼핑", "Hmall", "여행사"]
        respx.get("https://biz.adpick.co.kr/api/TESTKEY/malls").mock(return_value=httpx.Response(200, json={"success": True, "data": [
            {"cp_code": f"m{i}", "name": n} for i, n in enumerate(names)]}))
        search = respx.get("https://biz.adpick.co.kr/api/TESTKEY/search").mock(return_value=httpx.Response(200, json={"success": True, "data": []}))
        provider = AdpickProvider()
        codes = lambda calls: {c.request.url.params["cp_code"] for c in calls}  # noqa: E731
        await provider.search_products(SearchQuery(keyword="두부"))
        assert codes(list(search.calls)) == {"m0", "m1", "m2", "m3"}  # 11번가·SSG·GS SHOP·풀무원
        seen = len(search.calls)
        await provider.search_products(SearchQuery(keyword="세탁기"))
        assert codes(list(search.calls)[seen:]) == {"m0", "m1", "m4", "m5"}  # 11번가·SSG·하이마트·롯데홈쇼핑
        seen = len(search.calls)
        await provider.search_products(SearchQuery(keyword="두부", breadth="narrow"))
        assert len(search.calls) - seen == 2  # 장바구니 대조는 2곳만
    finally:
        get_settings.cache_clear()


async def test_external_search_gives_links_only(client):
    resp = await client.get("/api/v1/external-search", params={"q": "신라면 5개입"})
    assert resp.status_code == 200
    data = resp.json()
    names = [s["name"] for s in data["sites"]]
    assert "쿠팡" in names and "컬리" in names
    assert all(s["url"].startswith("https://") and "%EC%8B%A0%EB%9D%BC%EB%A9%B4%205" in s["url"] for s in data["sites"])
    assert set(data["sites"][0]) == {"name", "url"}  # 상품·가격은 없다. 링크뿐이다
