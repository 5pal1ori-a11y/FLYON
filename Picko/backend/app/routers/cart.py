"""장바구니 캡처 분석 → 상품별 최저가, 쿠폰 등록·적용."""
from datetime import date
from decimal import Decimal

from fastapi import APIRouter
from sqlalchemy import delete, select

from .. import cartscan, search_service
from ..deps import DB, CurrentUser, OptionalUser, rate_limit
from ..errors import ApiError, not_found
from ..models import Coupon
from ..providers.base import SearchQuery
from ..schemas import (
    CartCandidateOut,
    CartItemOut,
    CartMatchIn,
    CartMatchOut,
    CartParseOut,
    CouponDraftOut,
    CouponIn,
    CouponOut,
    TextIn,
    product_out,
)

router = APIRouter(tags=["장바구니·쿠폰"])
MAX_COUPONS = 50
COUPON_NOTE = "쿠폰 적용가는 등록한 쿠폰 조건으로 계산한 예상 금액이에요. 실제 적용 여부는 쇼핑몰 결제 화면에서 확인해 주세요."


@router.post("/cart/parse", response_model=CartParseOut, summary="장바구니 캡처에서 읽은 글자를 상품 목록으로 정리",
             dependencies=[rate_limit("cart-parse", 20)])
async def parse_cart(body: TextIn):
    items = cartscan.parse_cart_text(body.text)
    return CartParseOut(
        items=[CartItemOut(name=i.name, price=i.price, quantity=i.quantity) for i in items],
        notice=None if items else "상품명과 가격을 찾지 못했어요. 상품명과 가격이 함께 보이게 캡처하거나 직접 입력해 주세요.",
    )


@router.post("/cart/match", response_model=CartMatchOut, summary="장바구니 상품 하나의 최저가 찾기(쿠폰 적용)",
             dependencies=[rate_limit("cart-match", 30)])
async def match_cart_item(body: CartMatchIn, db: DB, user: OptionalUser):
    keyword = cartscan.search_keyword(body.name)
    result = await search_service.search(db, SearchQuery(keyword=keyword, limit=30, breadth="narrow"))
    if result.data_status == "no_provider":
        return CartMatchOut(status="no_provider", query=keyword, notice=result.notice)
    if result.data_status == "all_failed":
        busy = any("한도" in (p.message or "") or "쉬는" in (p.message or "") for p in result.providers)
        return CartMatchOut(status="busy" if busy else "failed", query=keyword, notice=result.notice)

    coupons: list[Coupon] = []
    if user is not None:
        coupons = list((await db.scalars(select(Coupon).where(Coupon.user_id == user.id))).all())
    candidates: list[CartCandidateOut] = []
    for product in result.products:
        out = product_out(product)
        for offer in out.offers:
            if offer.price is None:
                continue
            certainty, caution = cartscan.similarity(body.name, offer.title)
            if certainty is None:
                continue
            if caution is None and body.price is not None and body.price > 0 and offer.price < body.price * Decimal("0.4"):
                caution = "가격 차이가 커서 다른 상품일 수 있어요"
            coupon, off = cartscan.best_coupon(coupons, offer.seller_name, offer.price)
            candidates.append(CartCandidateOut(
                product=out, offer_id=offer.id, seller_name=offer.seller_name, title=offer.title, price=offer.price,
                shipping_fee=offer.shipping_fee, coupon_id=coupon.id if coupon else None, coupon_name=coupon.name if coupon else None,
                coupon_discount=off, final_price=offer.price - off, certainty=certainty, caution=caution,
            ))
    # 주의 문구가 없는 후보를 앞에, 그 안에서는 모델번호가 일치하는 것과 싼 것을 앞에 둔다
    candidates.sort(key=lambda c: (c.caution is not None, c.certainty != "same", c.final_price))
    candidates = candidates[:6]
    if not candidates:
        return CartMatchOut(status="not_found", query=keyword, notice="연결된 쇼핑몰에서 같은 상품을 찾지 못했어요.")
    # '최저가'와 '아낄 수 있는 금액'은 용량·수량·가격대가 어긋나지 않는 후보로만 말한다
    trusted = [c for c in candidates if c.caution is None]
    best = min(trusted, key=lambda c: c.final_price) if trusted else None
    saving = None
    if best is not None and body.price is not None and body.price > best.final_price:
        saving = body.price - best.final_price
    notices = []
    if best is None:
        notices.append("비슷한 상품은 있지만 용량·수량이나 가격대가 달라 최저가로 단정하지 않았어요.")
    if any(c.coupon_id for c in candidates):
        notices.append(COUPON_NOTE)
    return CartMatchOut(status="ok", query=keyword, candidates=candidates, best_offer_id=best.offer_id if best else None, saving=saving,
                        notice=" ".join(notices) or None)


def _coupon_out(c: Coupon) -> CouponOut:
    return CouponOut(id=c.id, mall=c.mall, name=c.name, kind=c.kind, value=c.value, min_order=c.min_order, max_discount=c.max_discount,
                     expires_on=c.expires_on, expired=c.expires_on is not None and c.expires_on < date.today(), created_at=c.created_at)


@router.get("/coupons", response_model=list[CouponOut], summary="내 쿠폰")
async def list_coupons(user: CurrentUser, db: DB):
    rows = (await db.scalars(select(Coupon).where(Coupon.user_id == user.id).order_by(Coupon.id.desc()))).all()
    return [_coupon_out(c) for c in rows]


@router.post("/coupons", response_model=CouponOut, status_code=201, summary="쿠폰 등록")
async def add_coupon(body: CouponIn, user: CurrentUser, db: DB):
    count = len((await db.scalars(select(Coupon.id).where(Coupon.user_id == user.id))).all())
    if count >= MAX_COUPONS:
        raise ApiError(409, "limit_reached", f"쿠폰은 {MAX_COUPONS}개까지 등록할 수 있어요.")
    if body.kind == "percent" and body.value > 100:
        raise ApiError(422, "validation_error", "할인율은 100% 이하여야 해요.")
    coupon = Coupon(user_id=user.id, mall=(body.mall or "").strip(), name=body.name.strip(), kind=body.kind, value=body.value,
                    min_order=body.min_order, max_discount=body.max_discount if body.kind == "percent" else None, expires_on=body.expires_on)
    db.add(coupon)
    await db.commit()
    return _coupon_out(coupon)


@router.delete("/coupons/{coupon_id}", status_code=204, summary="쿠폰 삭제")
async def delete_coupon(coupon_id: int, user: CurrentUser, db: DB):
    result = await db.execute(delete(Coupon).where(Coupon.id == coupon_id, Coupon.user_id == user.id))
    if result.rowcount == 0:
        raise not_found("쿠폰")
    await db.commit()


@router.post("/coupons/parse", response_model=CouponDraftOut, summary="쿠폰 캡처에서 읽은 글자로 등록 양식 채우기",
             dependencies=[rate_limit("coupon-parse", 20)])
async def parse_coupon(body: TextIn, user: CurrentUser):
    draft = cartscan.parse_coupon_text(body.text)
    return CouponDraftOut(**draft, recognized=draft["kind"] is not None, malls=cartscan.MALLS)
