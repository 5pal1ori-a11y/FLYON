"""상품 정규화 · 동일 상품 식별 · 오퍼 저장.

동일 상품 병합 원칙: '확실할 때만' 합친다.
  1) 바코드(GTIN)가 같으면 같은 상품
  2) 브랜드와 모델번호가 모두 확인되고 둘 다 같으면 같은 상품
  3) 그 밖에는 오퍼마다 별도 상품으로 둔다(임의 병합 금지)
"""
import re
from datetime import UTC, datetime
from decimal import Decimal

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload
from sqlalchemy.orm.attributes import set_committed_value

from .models import Brand, Category, DataIssue, PriceHistory, Product, ProductOffer, Provider
from .providers.base import DataPolicy, RawOffer

_UNIT = re.compile(
    r"^\d+(\.\d+)?(ml|l|g|kg|mg|gb|tb|mb|w|kw|v|mah|ah|cm|mm|m|km|hz|khz|k|p|ea|x\d+.*|in|inch|oz|lb|t|d|h|세대|종|개|매|입|팩|인치|단|인용|리터|평|도)$",
    re.IGNORECASE,
)
_MODEL = re.compile(r"[A-Za-z0-9][A-Za-z0-9\-_/]{2,}[A-Za-z0-9]")
_GENERIC = {"usb3", "usb2", "mp3", "mp4", "ip67", "ip68", "ipx4", "ipx5", "ipx7", "wifi6", "5g", "4k", "8k", "h264", "h265", "uv400", "spf50", "type-c", "a4", "a3", "b5", "3in1", "2in1"}


def norm(text: str | None) -> str:
    return re.sub(r"[^0-9a-z가-힣]", "", (text or "").lower())


def extract_model_number(title: str) -> str | None:
    """상품명에서 모델번호로 볼 수 있는 토큰(영문+숫자 혼합, 4자 이상)을 찾는다. 애매하면 None."""
    for token in _MODEL.findall(title):
        if len(token) < 4 or token.lower() in _GENERIC or _UNIT.match(token):
            continue
        has_alpha = any(c.isalpha() for c in token)
        has_digit = any(c.isdigit() for c in token)
        digits = sum(c.isdigit() for c in token)
        if has_alpha and has_digit and (digits >= 2 or ("-" in token and len(token) >= 5)):
            return token.upper()
    return None


def match_key_for(offer: RawOffer) -> tuple[str, str | None]:
    """(match_key, model_number). 확실한 식별자가 없으면 offer 단위 키."""
    if offer.barcode and offer.barcode.isdigit() and len(offer.barcode) in (8, 12, 13, 14):
        return f"gtin:{offer.barcode}", offer.model_number
    brand = norm(offer.brand or offer.maker)
    model = offer.model_number or extract_model_number(offer.title)
    if brand and model and len(norm(model)) >= 4:
        return f"bm:{brand}:{norm(model)}", model
    return f"offer:{offer.provider_code}:{offer.external_id}", model


# 공급처 원본 카테고리 → 우리 대분류 slug. 앞에서부터 먼저 맞는 것을 쓴다.
_CATEGORY_RULES: list[tuple[str, tuple[str, ...]]] = [
    ("pets", ("반려", "애완", "강아지", "고양이")),
    ("baby-kids", ("출산", "육아", "유아", "아동", "완구")),
    ("car", ("자동차",)),
    ("beauty", ("화장품", "미용", "뷰티")),
    ("food", ("식품", "음료", "건강식품")),
    ("sports", ("스포츠", "레저", "캠핑", "골프", "등산")),
    ("furniture", ("가구", "인테리어", "침구")),
    ("appliances", ("생활가전", "주방가전", "계절가전", "청소기", "세탁기", "냉장고", "에어컨")),
    ("digital", ("디지털", "가전", "컴퓨터", "휴대폰", "음향", "카메라", "게임")),
    ("fashion", ("패션", "의류", "잡화", "신발", "가방")),
    ("living", ("생활", "건강", "주방", "욕실", "세제")),
    ("hobby", ("취미", "문구", "도서", "악기", "오피스")),
]


def category_slug_for(path: list[str]) -> str | None:
    joined = " ".join(path)
    if not joined:
        return None
    for slug, keywords in _CATEGORY_RULES:
        if any(k in joined for k in keywords):
            return slug
    return "etc"


async def upsert_offers(
    db: AsyncSession, offers: list[RawOffer], providers: dict[str, Provider], policies: dict[str, DataPolicy]
) -> list[Product]:
    """정규화된 오퍼를 저장하고, 입력 순서를 유지한 '중복 제거된' 상품 목록을 돌려준다."""
    if not offers:
        return []
    keyed = [(o, *match_key_for(o)) for o in offers if o.provider_code in providers]
    keys = {k for _, k, _ in keyed}

    categories = {c.slug: c.id for c in (await db.scalars(select(Category).where(Category.parent_id.is_(None)))).all()}
    brand_names = {norm(o.brand): o.brand for o, _, _ in keyed if o.brand and norm(o.brand)}
    brands = {b.normalized_name: b for b in (await db.scalars(select(Brand).where(Brand.normalized_name.in_(brand_names)))).all()} if brand_names else {}
    for n, name in brand_names.items():
        if n not in brands:
            brands[n] = Brand(name=name, normalized_name=n)
            db.add(brands[n])
    await db.flush()

    products = {p.match_key: p for p in (await db.scalars(select(Product).where(Product.match_key.in_(keys)))).all()}
    ext_ids = {o.external_id for o, _, _ in keyed}
    existing_offers = {
        (o.provider_id, o.external_product_id): o
        for o in (await db.scalars(select(ProductOffer).where(ProductOffer.external_product_id.in_(ext_ids)))).all()
    }

    ordered: list[str] = []
    now = datetime.now(UTC)

    def policy_for(raw: RawOffer) -> DataPolicy:
        return policies.get(raw.provider_code) or DataPolicy.from_dict(providers[raw.provider_code].data_policy)

    # DB 왕복을 줄이려고 두 번에 나눠 저장한다: ① 새 상품을 한꺼번에, ② 오퍼를 한꺼번에.
    for raw, key, model in keyed:
        policy = policy_for(raw)
        product = products.get(key)
        if product is None:
            slug = category_slug_for(raw.category_path)
            product = Product(
                canonical_name=raw.title, model_number=model, barcode=raw.barcode, match_key=key,
                brand_id=brands[norm(raw.brand)].id if raw.brand and norm(raw.brand) in brands else None,
                category_id=categories.get(slug) if slug else None,
                representative_image_url=raw.image_url if policy.image_use == "hotlink" else None,
                source_category=" > ".join(raw.category_path) or None, attributes={}, is_mock=raw.is_mock,
            )
            db.add(product)
            products[key] = product
        elif product.representative_image_url is None and raw.image_url and policy.image_use == "hotlink":
            product.representative_image_url = raw.image_url
        if key not in ordered:
            ordered.append(key)
    await db.flush()

    created: list[tuple[ProductOffer, RawOffer]] = []
    history: list[tuple[ProductOffer, RawOffer]] = []
    touched: list[tuple[ProductOffer, datetime]] = []
    for raw, key, _ in keyed:
        provider, policy, product = providers[raw.provider_code], policy_for(raw), products[key]
        offer = existing_offers.get((provider.id, raw.external_id))
        price_changed = offer is None or offer.price != raw.price
        values = dict(
            product_id=product.id, title=raw.title, seller_name=raw.seller_name, price=raw.price,
            shipping_fee=raw.shipping_fee, discount_price=raw.discount_price, option_data=raw.option_data,
            product_url=raw.product_url, image_url=raw.image_url if policy.image_use == "hotlink" else None,
            availability_status=raw.availability, raw=raw.raw if policy.retention_hours > 0 else {},
            is_mock=raw.is_mock, data_updated_at=raw.fetched_at or now,
        )
        if offer is None:
            offer = ProductOffer(provider_id=provider.id, external_product_id=raw.external_id, **values)
            db.add(offer)
            existing_offers[(provider.id, raw.external_id)] = offer
            created.append((offer, raw))
        else:
            # 바뀐 값만 고친다. 조회 시각은 아래에서 한 번의 UPDATE 로 모아서 갱신한다(오퍼마다 왕복하지 않게).
            stamp = values.pop("data_updated_at")
            for k, v in values.items():
                if getattr(offer, k) != v:
                    setattr(offer, k, v)
            touched.append((offer, stamp))
        if policy.price_history and raw.price is not None and price_changed:
            history.append((offer, raw))
    await db.flush()
    if touched:
        stamp = max(t for _, t in touched)
        await db.execute(update(ProductOffer).where(ProductOffer.id.in_([o.id for o, _ in touched])).values(data_updated_at=stamp)
                         .execution_options(synchronize_session=False))
        for offer, _ in touched:
            set_committed_value(offer, "data_updated_at", stamp)
    for offer, raw in created:
        if raw.price is None:
            db.add(DataIssue(kind="price", provider_code=raw.provider_code, offer_id=offer.id, detail=f"가격 없음: {raw.title[:120]}"))
    for offer, raw in history:
        db.add(PriceHistory(offer_id=offer.id, price=raw.price, shipping_fee=raw.shipping_fee, discount_price=raw.discount_price))
    await db.commit()
    return await load_products(db, [products[k].id for k in ordered])


async def load_products(db: AsyncSession, ids: list[int]) -> list[Product]:
    if not ids:
        return []
    rows = (await db.scalars(
        select(Product).where(Product.id.in_(ids)).options(selectinload(Product.offers)).execution_options(populate_existing=True)
    )).all()
    by_id = {p.id: p for p in rows}
    return [by_id[i] for i in ids if i in by_id]


def effective_price(offer: ProductOffer) -> Decimal | None:
    """실제 결제 예상가(할인가 우선). 배송비는 '정보 없음'일 수 있어 여기에 더하지 않는다."""
    return offer.discount_price if offer.discount_price is not None else offer.price


def best_offer(product: Product) -> ProductOffer | None:
    priced = [o for o in product.offers if effective_price(o) is not None]
    return min(priced, key=lambda o: effective_price(o)) if priced else (product.offers[0] if product.offers else None)
