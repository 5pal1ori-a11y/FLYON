from datetime import date, datetime
from decimal import Decimal
from typing import Literal

from pydantic import AliasChoices, BaseModel, ConfigDict, EmailStr, Field

from . import catalog
from .models import Product, ProductOffer
from .providers.base import DataPolicy


class ErrorBody(BaseModel):
    code: str
    message: str


class ErrorResponse(BaseModel):
    error: ErrorBody


# ── 인증/사용자 ────────────────────────────────────────────────────────
class EmailAuthIn(BaseModel):
    mode: str = Field(pattern="^(login|signup)$", examples=["signup"])
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    display_name: str | None = Field(default=None, max_length=60)
    # signup 필수 동의(만 14세 이상, 이용약관, 개인정보 처리방침)
    agree_terms: bool = False
    agree_privacy: bool = False
    # iOS 의 자동 snake_case 변환은 숫자 앞에 밑줄을 넣지 않아 confirm_age14 로 온다. 둘 다 받는다.
    confirm_age_14: bool = Field(default=False, validation_alias=AliasChoices("confirm_age_14", "confirm_age14"))


class AppleAuthIn(BaseModel):
    identity_token: str
    authorization_code: str | None = None
    display_name: str | None = Field(default=None, max_length=60)
    agree_terms: bool = False
    agree_privacy: bool = False
    # iOS 의 자동 snake_case 변환은 숫자 앞에 밑줄을 넣지 않아 confirm_age14 로 온다. 둘 다 받는다.
    confirm_age_14: bool = Field(default=False, validation_alias=AliasChoices("confirm_age_14", "confirm_age14"))


class RefreshIn(BaseModel):
    refresh_token: str


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    email: str | None
    display_name: str | None
    tier: str
    is_admin: bool
    has_apple: bool = False
    created_at: datetime


class TokenOut(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserOut


class UserPatch(BaseModel):
    display_name: str | None = Field(default=None, max_length=60)


class PreferencesOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    budget_min: Decimal | None = None
    budget_max: Decimal | None = None
    preferred_brands: list[str] = []
    excluded_brands: list[str] = []
    priorities: list[str] = []
    personalization_enabled: bool = True
    save_history_enabled: bool = True


class PreferencesPatch(BaseModel):
    budget_min: Decimal | None = Field(default=None, ge=0)
    budget_max: Decimal | None = Field(default=None, ge=0)
    preferred_brands: list[str] | None = Field(default=None, max_length=30)
    excluded_brands: list[str] | None = Field(default=None, max_length=30)
    priorities: list[str] | None = Field(default=None, max_length=10)
    personalization_enabled: bool | None = None
    save_history_enabled: bool | None = None
    clear_budget: bool = False


# ── 카탈로그 ───────────────────────────────────────────────────────────
class CategoryOut(BaseModel):
    id: int
    parent_id: int | None
    slug: str
    name: str
    icon: str | None
    search_keyword: str | None
    compare_attributes: list[dict] = []
    children: list["CategoryOut"] = []


class OfferOut(BaseModel):
    id: int
    product_id: int
    provider_code: str
    provider_name: str
    seller_name: str | None
    title: str
    price: Decimal | None  # null = 가격 확인 불가
    discount_price: Decimal | None
    effective_price: Decimal | None
    shipping_fee: Decimal | None  # null = 배송비 정보 없음
    currency: str
    image_url: str | None
    availability_status: str
    option_data: dict
    data_updated_at: datetime
    is_affiliate: bool
    attribution: str
    price_tracking_supported: bool
    is_mock: bool


class ProductOut(BaseModel):
    id: int
    name: str
    brand: str | None
    model_number: str | None
    category_id: int | None
    source_category: str | None
    image_url: str | None
    lowest_price: Decimal | None
    highest_price: Decimal | None
    offer_count: int
    best_offer_id: int | None
    price_updated_at: datetime | None
    price_tracking_supported: bool
    attributes: dict
    is_mock: bool
    offers: list[OfferOut] = []


def offer_out(o: ProductOffer) -> OfferOut:
    policy = DataPolicy.from_dict(o.provider.data_policy)
    return OfferOut(
        id=o.id, product_id=o.product_id, provider_code=o.provider.code, provider_name=o.provider.name,
        seller_name=o.seller_name, title=o.title, price=o.price, discount_price=o.discount_price,
        effective_price=catalog.effective_price(o), shipping_fee=o.shipping_fee, currency=o.currency,
        image_url=o.image_url if policy.image_use == "hotlink" else None,
        availability_status=o.availability_status, option_data=o.option_data or {},
        data_updated_at=o.data_updated_at, is_affiliate=policy.affiliate, attribution=policy.attribution,
        price_tracking_supported=policy.price_tracking, is_mock=o.is_mock,
    )


def product_out(p: Product, *, with_offers: bool = True) -> ProductOut:
    offers = sorted((offer_out(o) for o in p.offers), key=lambda o: (o.effective_price is None, o.effective_price or 0))
    prices = [o.effective_price for o in offers if o.effective_price is not None]
    best = catalog.best_offer(p)
    return ProductOut(
        id=p.id, name=p.canonical_name, brand=p.brand.name if p.brand else None, model_number=p.model_number,
        category_id=p.category_id, source_category=p.source_category, image_url=p.representative_image_url,
        lowest_price=min(prices) if prices else None, highest_price=max(prices) if prices else None,
        offer_count=len(offers), best_offer_id=best.id if best else None,
        price_updated_at=max((o.data_updated_at for o in offers), default=None),
        price_tracking_supported=any(o.price_tracking_supported for o in offers),
        attributes=p.attributes or {}, is_mock=p.is_mock, offers=offers if with_offers else [],
    )


class ProviderStatus(BaseModel):
    code: str
    name: str
    status: str  # ok | failed
    message: str | None = None
    attribution: str = ""
    is_affiliate: bool = False


class SearchResponse(BaseModel):
    query: str
    total: int
    page: int
    products: list[ProductOut]
    providers: list[ProviderStatus]
    # no_provider: 연결된 공급처 없음 / all_failed: 전부 장애 / ok
    data_status: str
    notice: str | None = None
    available_filters: dict = {}


# ── 비교/관심/알림 ─────────────────────────────────────────────────────
class ComparisonIn(BaseModel):
    product_ids: list[int] = Field(min_length=2, max_length=4)
    title: str | None = Field(default=None, max_length=200)


class ComparisonRow(BaseModel):
    key: str
    label: str
    values: list[str | None]


class ComparisonOut(BaseModel):
    id: int
    title: str | None
    created_at: datetime
    products: list[ProductOut]
    rows: list[ComparisonRow]
    analysis: dict


class WishlistIn(BaseModel):
    product_id: int


class WishlistOut(BaseModel):
    id: int
    created_at: datetime
    price_when_added: Decimal | None
    price_change: Decimal | None  # 저장 시점 대비 현재 최저가 변화(음수 = 내림). 확인 불가면 null
    product: ProductOut
    alert: "PriceAlertOut | None" = None


class PriceAlertIn(BaseModel):
    product_id: int
    target_price: Decimal = Field(gt=0)


class PriceAlertPatch(BaseModel):
    target_price: Decimal | None = Field(default=None, gt=0)
    is_active: bool | None = None


class PriceAlertOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    product_id: int
    target_price: Decimal
    is_active: bool
    status: str  # watching | triggered | unsupported
    last_price: Decimal | None
    last_checked_at: datetime | None
    triggered_at: datetime | None


class PricePoint(BaseModel):
    recorded_at: datetime
    price: Decimal


class ClickOut(BaseModel):
    url: str
    is_affiliate: bool
    disclosure: str | None = None


class NotificationTokenIn(BaseModel):
    token: str = Field(min_length=32, max_length=200)
    environment: str = Field(default="production", pattern="^(sandbox|production)$")


class SearchHistoryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    query: str
    kind: str
    result_count: int
    created_at: datetime


class PlanOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    code: str
    name: str
    price_krw: int
    daily_ai_searches: int
    max_wishlist: int
    price_alerts_enabled: bool
    features: list[str]
    apple_product_id: str | None


# ── 장바구니·쿠폰 ─────────────────────────────────────────────────────
class TextIn(BaseModel):
    text: str = Field(min_length=1, max_length=8000)  # 기기에서 읽은 글자. 사진은 받지 않는다


class CartItemOut(BaseModel):
    name: str
    price: int | None
    quantity: int


class CartParseOut(BaseModel):
    items: list[CartItemOut]
    notice: str | None = None


class CartMatchIn(BaseModel):
    name: str = Field(min_length=2, max_length=200)
    price: Decimal | None = Field(default=None, ge=0)
    quantity: int = Field(default=1, ge=1, le=99)


class CartCandidateOut(BaseModel):
    product: ProductOut
    offer_id: int
    seller_name: str | None
    title: str
    price: Decimal
    shipping_fee: Decimal | None  # null = 배송비 정보 없음
    coupon_id: int | None
    coupon_name: str | None
    coupon_discount: Decimal
    final_price: Decimal          # 가격 - 쿠폰 할인(배송비 제외)
    certainty: str                # same(모델번호 일치) | similar(이름이 비슷함)
    caution: str | None


class CartMatchOut(BaseModel):
    status: str                   # ok | not_found | busy | failed | no_provider
    query: str
    candidates: list[CartCandidateOut] = []
    best_offer_id: int | None = None
    saving: Decimal | None = None  # 장바구니 가격 대비 아낄 수 있는 금액(더 싼 후보가 있을 때만)
    notice: str | None = None


class CouponIn(BaseModel):
    mall: str | None = Field(default=None, max_length=60)
    name: str = Field(min_length=1, max_length=80)
    kind: Literal["percent", "amount"]
    value: Decimal = Field(gt=0)
    min_order: Decimal | None = Field(default=None, ge=0)
    max_discount: Decimal | None = Field(default=None, gt=0)
    expires_on: date | None = None


class CouponOut(BaseModel):
    id: int
    mall: str
    name: str
    kind: str
    value: Decimal
    min_order: Decimal | None
    max_discount: Decimal | None
    expires_on: date | None
    expired: bool
    created_at: datetime


class CouponDraftOut(BaseModel):
    recognized: bool
    mall: str | None
    name: str | None
    kind: str | None
    value: Decimal | None
    min_order: Decimal | None
    max_discount: Decimal | None
    expires_on: date | None
    malls: list[str]
