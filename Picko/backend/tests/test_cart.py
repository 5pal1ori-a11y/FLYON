"""장바구니 캡처 분석, 같은 상품 찾기, 쿠폰 등록·적용."""
from datetime import date
from decimal import Decimal

from app import cartscan
from app.models import Coupon

API = "/api/v1"

CART = """장바구니
전체선택 (2/2)
[농심] 신라면 120g 5개입
옵션변경
4,980원 4,480원
수량 2
무료배송
데모사운드 노이즈캔슬링 무선 이어폰
DS-NC7 블랙
129,000원
배송비 3,000원
총 상품금액 137,960원
주문하기"""


def test_parse_cart_text_groups_names_prices_and_quantity():
    items = cartscan.parse_cart_text(CART)
    assert [(i.name, i.price, i.quantity) for i in items] == [
        ("[농심] 신라면 120g 5개입", 4480, 2),            # 정가·할인가가 같이 있으면 낮은 값
        ("데모사운드 노이즈캔슬링 무선 이어폰 DS-NC7 블랙", 129000, 1),  # 두 줄 상품명, 배송비·합계는 상품이 아니다
    ]
    assert cartscan.parse_cart_text("주문하기\n결제 12,000원") == []


def test_search_keyword_and_similarity():
    assert cartscan.search_keyword("데모사운드 노이즈캔슬링 무선 이어폰 DS-NC7 블랙") == "DS-NC7"
    assert cartscan.search_keyword("[농심] 신라면 120g 5개입") == "신라면"
    assert cartscan.similarity("무선 이어폰 DS-NC7 블랙", "DEMO SOUND DS-NC7 Noise Cancelling")[0] == "same"
    assert cartscan.similarity("무선 이어폰 DS-NC7", "무선 이어폰 DS-AB1")[0] is None  # 모델번호가 다르면 다른 상품
    certainty, caution = cartscan.similarity("[농심] 신라면 120g 5개입", "농심 신라면 120g 40개입 박스")
    assert certainty == "similar" and "수량" in caution
    assert cartscan.similarity("신라면 120g 5개입", "삼양 불닭볶음면 140g 5개입")[0] is None
    assert cartscan.similarity("갤럭시 버즈3 프로 SM-R630", "버즈3 프로 이어팁 SM-R630")[0] is None  # 모델번호가 같아도 부속품은 제외
    assert cartscan.similarity("버즈3 프로 케이스 SM-R630", "버즈3 프로 케이스 SM-R630")[0] == "same"  # 부속품을 찾는 중이면 그대로


def test_coupon_text_and_discount_rules():
    draft = cartscan.parse_coupon_text("SSG.COM\n장보기 10% 할인쿠폰\n3만원 이상 구매 시 최대 5,000원\n2026.12.31 까지", today=date(2026, 12, 4))
    got = (draft["mall"], draft["kind"], draft["value"], draft["min_order"], draft["max_discount"], draft["expires_on"])
    assert got == ("SSG", "percent", 10, 30000, 5000, date(2026, 12, 31))
    amount = cartscan.parse_coupon_text("11번가 3천원 할인 쿠폰 2만원 이상 12월 20일까지", today=date(2026, 12, 4))
    assert (amount["mall"], amount["kind"], amount["value"], amount["min_order"], amount["expires_on"]) == ("11번가", "amount", 3000, 20000, date(2026, 12, 20))
    assert cartscan.parse_coupon_text("안녕하세요")["kind"] is None

    ten = Coupon(mall="SSG", name="10%", kind="percent", value=Decimal(10), min_order=Decimal(30000), max_discount=Decimal(5000))
    today = date(2026, 12, 4)
    assert cartscan.coupon_discount(ten, "SSG", Decimal(40000), today) == 4000
    assert cartscan.coupon_discount(ten, "SSG", Decimal(90000), today) == 5000      # 최대 할인액
    assert cartscan.coupon_discount(ten, "SSG", Decimal(20000), today) == 0         # 최소 주문 금액 미달
    assert cartscan.coupon_discount(ten, "11번가", Decimal(40000), today) == 0       # 다른 쇼핑몰
    ten.expires_on = date(2026, 12, 1)
    assert cartscan.coupon_discount(ten, "SSG", Decimal(40000), today) == 0         # 기간 만료
    any_mall = Coupon(mall="", name="3천원", kind="amount", value=Decimal(3000))
    assert cartscan.coupon_discount(any_mall, "11번가", Decimal(2000), today) == 2000  # 상품 가격보다 많이 깎지 않는다


async def test_cart_parse_and_match_with_coupon(client, auth):
    parsed = (await client.post(f"{API}/cart/parse", json={"text": CART})).json()
    assert [i["name"] for i in parsed["items"]][1].endswith("DS-NC7 블랙") and parsed["notice"] is None
    empty = (await client.post(f"{API}/cart/parse", json={"text": "주문하기"})).json()
    assert empty["items"] == [] and empty["notice"]

    item = parsed["items"][1]
    plain = (await client.post(f"{API}/cart/match", json=item)).json()
    assert plain["status"] == "ok" and plain["candidates"], plain
    best = next(c for c in plain["candidates"] if c["offer_id"] == plain["best_offer_id"])
    assert best["certainty"] == "same" and best["coupon_name"] is None and best["final_price"] == best["price"]
    assert all("DS-NC7" in c["title"].upper() for c in plain["candidates"])  # 다른 상품을 끼워 넣지 않는다

    # 쿠폰은 로그인한 사용자 것만, 조건이 맞는 판매처에만 적용된다
    assert (await client.get(f"{API}/coupons")).status_code == 401
    seller = best["seller_name"]
    made = await client.post(f"{API}/coupons", headers=auth, json={"mall": seller, "name": "테스트 10%", "kind": "percent", "value": 10, "max_discount": 5000})
    assert made.status_code == 201
    assert (await client.post(f"{API}/coupons", headers=auth, json={"name": "x", "kind": "percent", "value": 150})).status_code == 422
    with_coupon = (await client.post(f"{API}/cart/match", headers=auth, json=item)).json()
    applied = next(c for c in with_coupon["candidates"] if c["seller_name"] == seller)
    expected = min(Decimal(applied["price"]) * Decimal("0.1"), Decimal(5000))
    assert Decimal(applied["coupon_discount"]) == expected and Decimal(applied["final_price"]) == Decimal(applied["price"]) - expected
    assert applied["coupon_name"] == "테스트 10%" and with_coupon["notice"]
    again = (await client.post(f"{API}/cart/match", json=item)).json()  # 로그인하지 않으면 남의 쿠폰이 적용되지 않는다
    assert all(c["coupon_name"] is None for c in again["candidates"])

    missing = (await client.post(f"{API}/cart/match", json={"name": "세상에 없는 상품 ZZ-9999X"})).json()
    assert missing["status"] == "not_found" and missing["candidates"] == []

    coupons = (await client.get(f"{API}/coupons", headers=auth)).json()
    assert len(coupons) == 1 and coupons[0]["expired"] is False
    assert (await client.delete(f"{API}/coupons/{coupons[0]['id']}", headers=auth)).status_code == 204
    assert (await client.delete(f"{API}/coupons/{coupons[0]['id']}", headers=auth)).status_code == 404
    draft = (await client.post(f"{API}/coupons/parse", headers=auth, json={"text": "11번가 5,000원 할인쿠폰\n3만원 이상"})).json()
    assert draft["recognized"] and draft["mall"] == "11번가" and Decimal(draft["value"]) == 5000 and Decimal(draft["min_order"]) == 30000
