"""비교 · 관심 상품 · 가격 알림."""
import re
from decimal import Decimal

from fastapi import APIRouter
from sqlalchemy import delete, func, select

from .. import catalog
from ..ai.intent import won
from ..deps import DB, CurrentUser, DeviceId, OptionalUser, get_setting, plan_for, rate_limit
from ..errors import ApiError, forbidden, not_found
from ..models import Category, Comparison, ComparisonItem, PriceAlert, Product, Wishlist
from ..schemas import (
    ComparisonIn,
    ComparisonOut,
    ComparisonRow,
    PriceAlertIn,
    PriceAlertOut,
    PriceAlertPatch,
    ProductOut,
    WishlistIn,
    WishlistOut,
    product_out,
)

router = APIRouter(dependencies=[rate_limit("api", 120)])

_TITLE_ATTRS = {
    "storage": re.compile(r"(\d+(?:\.\d+)?\s?(?:TB|GB))", re.IGNORECASE),
    "screen": re.compile(r"(\d+(?:\.\d+)?\s?(?:인치|형|\"))"),
    "weight": re.compile(r"(\d+(?:\.\d+)?\s?(?:kg|g))(?![a-zA-Z])", re.IGNORECASE),
    "volume": re.compile(r"(\d+(?:\.\d+)?\s?(?:ml|mL|L|리터))(?![a-zA-Z])"),
    "capacity": re.compile(r"(\d+(?:\.\d+)?\s?(?:L|리터|kg|인용))(?![a-zA-Z])"),
    "power": re.compile(r"(\d+(?:\.\d+)?\s?(?:W|kW))(?![a-zA-Z])"),
    "battery": re.compile(r"(\d[\d,]*\s?mAh)", re.IGNORECASE),
    "count": re.compile(r"(\d+\s?(?:개입|개|매|입|팩|정|캡슐|롤|포))"),
}


def _attr(product: Product, key: str) -> str | None:
    """카테고리 비교 속성 값. 공급처가 준 값(attributes/option_data)이 우선, 없으면 상품명에서 읽히는 표기만 쓴다."""
    value = (product.attributes or {}).get(key)
    if value:
        return str(value)
    for offer in product.offers:
        if (offer.option_data or {}).get(key):
            return str(offer.option_data[key])
    pattern = _TITLE_ATTRS.get(key)
    match = pattern.search(product.canonical_name) if pattern else None
    return f"{match.group(1)} (상품명 기준)" if match else None


async def build_comparison(db, comparison: Comparison) -> ComparisonOut:
    products = await catalog.load_products(db, [i.product_id for i in comparison.items])
    outs: list[ProductOut] = [product_out(p) for p in products]
    bests = [catalog.best_offer(p) for p in products]

    def money(v) -> str | None:
        return won(v) if v is not None else None

    rows = [
        ComparisonRow(key="price", label="최저가", values=[money(o.lowest_price) for o in outs]),
        ComparisonRow(key="brand", label="브랜드", values=[o.brand for o in outs]),
        ComparisonRow(key="model", label="모델", values=[o.model_number for o in outs]),
        ComparisonRow(key="seller", label="판매처", values=[(b.seller_name or b.provider.name) if b else None for b in bests]),
        ComparisonRow(key="shipping", label="배송비", values=[
            None if b is None or b.shipping_fee is None else ("무료" if b.shipping_fee == 0 else won(b.shipping_fee)) for b in bests]),
        ComparisonRow(key="offers", label="비교 가능한 판매처", values=[f"{o.offer_count}곳" for o in outs]),
    ]
    # 카테고리에 따라 비교 속성을 동적으로 구성한다. 서로 다른 카테고리면 공통 항목만 비교한다.
    category_ids = {p.category_id for p in products}
    same_category = len(category_ids) == 1 and None not in category_ids
    if same_category:
        category = await db.get(Category, category_ids.pop())
        for attr in (category.compare_attributes or []) if category else []:
            values = [_attr(p, attr["key"]) for p in products]
            if any(values):  # 값이 하나도 없는 속성은 표시하지 않는다
                rows.append(ComparisonRow(key=attr["key"], label=attr["label"], values=values))
    rows.append(ComparisonRow(key="reviews", label="사용자 평가", values=[None] * len(outs)))

    priced = [(o.lowest_price, i) for i, o in enumerate(outs) if o.lowest_price is not None]
    cheapest = min(priced)[1] if priced else None
    per_product = []
    for i, (out, best) in enumerate(zip(outs, bests, strict=True)):
        pros, cons = [], []
        if cheapest == i and len(priced) > 1:
            pros.append("비교 상품 중 가장 저렴해요")
        if best is not None and best.shipping_fee is not None and best.shipping_fee == 0:
            pros.append("무료배송이에요")
        if out.offer_count > 1:
            pros.append(f"판매처 {out.offer_count}곳에서 살 수 있어요")
        if out.lowest_price is None:
            cons.append("가격을 확인하지 못했어요")
        elif cheapest is not None and cheapest != i:
            diff = out.lowest_price - outs[cheapest].lowest_price
            if diff > 0:
                cons.append(f"가장 저렴한 상품보다 {won(diff)} 비싸요")
        if best is not None and best.shipping_fee is None:
            cons.append("배송비는 판매처에서 확인이 필요해요")
        per_product.append({"product_id": out.id, "pros": pros, "cons": cons,
                            "best_for": "가격을 가장 중요하게 보는 분" if cheapest == i and len(priced) > 1 else None})
    notes = ["사용자 평가(리뷰)는 연결된 공급처가 제공하지 않아 비교하지 못했어요."]
    if not same_category:
        notes.append("카테고리가 서로 달라 공통 항목만 비교했어요.")
    analysis = {"cheapest_product_id": outs[cheapest].id if cheapest is not None else None, "items": per_product, "notes": notes, "source": "rules"}
    return ComparisonOut(id=comparison.id, title=comparison.title, created_at=comparison.created_at, products=outs, rows=rows, analysis=analysis)


def _owns(row, user, device) -> bool:
    if row.user_id is not None:
        return user is not None and row.user_id == user.id
    return device is not None and row.device_id == device


@router.post("/comparisons", response_model=ComparisonOut, status_code=201, tags=["비교"], summary="상품 비교 생성(2~4개)")
async def create_comparison(body: ComparisonIn, db: DB, user: OptionalUser, device: DeviceId):
    ids = list(dict.fromkeys(body.product_ids))
    if len(ids) < 2:
        raise ApiError(422, "validation_error", "서로 다른 상품을 2개 이상 골라 주세요.")
    if user is None and device is None:
        raise ApiError(400, "device_required", "X-Device-Id 헤더가 필요해요.")
    found = (await db.scalars(select(Product.id).where(Product.id.in_(ids)))).all()
    if len(found) != len(ids):
        raise not_found("상품")
    comparison = Comparison(user_id=user.id if user else None, device_id=None if user else device, title=body.title)
    db.add(comparison)
    await db.flush()
    db.add_all([ComparisonItem(comparison_id=comparison.id, product_id=pid, position=i) for i, pid in enumerate(ids)])
    await db.commit()
    await db.refresh(comparison, ["items", "created_at"])
    return await build_comparison(db, comparison)


@router.get("/comparisons/{comparison_id}", response_model=ComparisonOut, tags=["비교"])
async def get_comparison(comparison_id: int, db: DB, user: OptionalUser, device: DeviceId):
    comparison = await db.get(Comparison, comparison_id)
    if comparison is None or not _owns(comparison, user, device):
        raise not_found("비교")
    return await build_comparison(db, comparison)


@router.delete("/comparisons/{comparison_id}", status_code=204, tags=["비교"])
async def delete_comparison(comparison_id: int, db: DB, user: OptionalUser, device: DeviceId):
    comparison = await db.get(Comparison, comparison_id)
    if comparison is None or not _owns(comparison, user, device):
        raise not_found("비교")
    await db.delete(comparison)
    await db.commit()


# ── 관심 상품 ──────────────────────────────────────────────────────────
async def _wishlist_out(db, rows: list[Wishlist], user_id: int) -> list[WishlistOut]:
    products = {p.id: p for p in await catalog.load_products(db, [w.product_id for w in rows])}
    alerts = {a.product_id: a for a in (await db.scalars(select(PriceAlert).where(PriceAlert.user_id == user_id))).all()}
    out = []
    for w in rows:
        product = products.get(w.product_id)
        if product is None:
            continue
        p = product_out(product)
        change = (p.lowest_price - w.price_when_added) if (p.lowest_price is not None and w.price_when_added is not None) else None
        alert = alerts.get(w.product_id)
        out.append(WishlistOut(id=w.id, created_at=w.created_at, price_when_added=w.price_when_added, price_change=change, product=p,
                               alert=PriceAlertOut.model_validate(alert) if alert else None))
    return out


@router.get("/wishlists", response_model=list[WishlistOut], tags=["관심 상품"])
async def list_wishlist(user: CurrentUser, db: DB):
    rows = (await db.scalars(select(Wishlist).where(Wishlist.user_id == user.id).order_by(Wishlist.id.desc()))).all()
    return await _wishlist_out(db, list(rows), user.id)


@router.post("/wishlists", response_model=WishlistOut, status_code=201, tags=["관심 상품"])
async def add_wishlist(body: WishlistIn, user: CurrentUser, db: DB):
    products = await catalog.load_products(db, [body.product_id])
    if not products:
        raise not_found("상품")
    row = await db.scalar(select(Wishlist).where(Wishlist.user_id == user.id, Wishlist.product_id == body.product_id))
    if row is None:
        plan = await plan_for(db, user)
        count = await db.scalar(select(func.count()).select_from(Wishlist).where(Wishlist.user_id == user.id))
        if plan is not None and count >= plan.max_wishlist:
            raise ApiError(409, "wishlist_full", f"관심 상품은 최대 {plan.max_wishlist}개까지 저장할 수 있어요.")
        row = Wishlist(user_id=user.id, product_id=body.product_id, price_when_added=product_out(products[0]).lowest_price)
        db.add(row)
        await db.commit()
        await db.refresh(row)
    return (await _wishlist_out(db, [row], user.id))[0]


@router.delete("/wishlists/{wishlist_id}", status_code=204, tags=["관심 상품"])
async def remove_wishlist(wishlist_id: int, user: CurrentUser, db: DB):
    row = await db.get(Wishlist, wishlist_id)
    if row is None or row.user_id != user.id:
        raise not_found("관심 상품")
    await db.execute(delete(PriceAlert).where(PriceAlert.user_id == user.id, PriceAlert.product_id == row.product_id))
    await db.delete(row)
    await db.commit()


# ── 가격 알림 ──────────────────────────────────────────────────────────
async def _require_alert_plan(db, user) -> None:
    if not (await get_setting(db, "billing"))["enforced"]:
        return
    plan = await plan_for(db, user)
    if plan is None or not plan.price_alerts_enabled:
        raise forbidden("가격 알림은 PLUS 이상에서 사용할 수 있어요.")


@router.get("/price-alerts", response_model=list[PriceAlertOut], tags=["가격 알림"])
async def list_alerts(user: CurrentUser, db: DB):
    return (await db.scalars(select(PriceAlert).where(PriceAlert.user_id == user.id).order_by(PriceAlert.id.desc()))).all()


@router.post("/price-alerts", response_model=PriceAlertOut, status_code=201, tags=["가격 알림"],
             summary="목표 가격 알림. 공급처가 가격 추적을 허용하지 않으면 status=unsupported 로 저장")
async def create_alert(body: PriceAlertIn, user: CurrentUser, db: DB):
    await _require_alert_plan(db, user)
    products = await catalog.load_products(db, [body.product_id])
    if not products:
        raise not_found("상품")
    out = product_out(products[0])
    alert = await db.scalar(select(PriceAlert).where(PriceAlert.user_id == user.id, PriceAlert.product_id == body.product_id))
    if alert is None:
        alert = PriceAlert(user_id=user.id, product_id=body.product_id, target_price=body.target_price)
        db.add(alert)
    alert.target_price, alert.is_active, alert.triggered_at = body.target_price, True, None
    alert.status = "watching" if out.price_tracking_supported else "unsupported"
    alert.last_price = out.lowest_price
    if not await db.scalar(select(Wishlist).where(Wishlist.user_id == user.id, Wishlist.product_id == body.product_id)):
        db.add(Wishlist(user_id=user.id, product_id=body.product_id, price_when_added=out.lowest_price))
    await db.commit()
    await db.refresh(alert)
    return alert


@router.patch("/price-alerts/{alert_id}", response_model=PriceAlertOut, tags=["가격 알림"])
async def patch_alert(alert_id: int, body: PriceAlertPatch, user: CurrentUser, db: DB):
    alert = await db.get(PriceAlert, alert_id)
    if alert is None or alert.user_id != user.id:
        raise not_found("가격 알림")
    if body.target_price is not None:
        alert.target_price = Decimal(body.target_price)
        if alert.status == "triggered":
            alert.status, alert.triggered_at = "watching", None
    if body.is_active is not None:
        alert.is_active = body.is_active
    await db.commit()
    await db.refresh(alert)
    return alert


@router.delete("/price-alerts/{alert_id}", status_code=204, tags=["가격 알림"])
async def delete_alert(alert_id: int, user: CurrentUser, db: DB):
    alert = await db.get(PriceAlert, alert_id)
    if alert is None or alert.user_id != user.id:
        raise not_found("가격 알림")
    await db.delete(alert)
    await db.commit()
