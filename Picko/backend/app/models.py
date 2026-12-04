"""DB 모델. 상세 설명은 docs/DATABASE.md 참고.

원칙: 상품(products)과 판매처 오퍼(product_offers) 분리, 금액은 NUMERIC, 시간은 UTC(timestamptz).
"""
from datetime import date, datetime
from decimal import Decimal

from sqlalchemy import (
    BigInteger,
    Boolean,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship

Money = Numeric(14, 2)


class Base(DeclarativeBase):
    # 서버 기본값·onupdate 값을 INSERT/UPDATE 시 RETURNING 으로 바로 받아 온다(비동기 세션에서 지연 로드 방지)
    __mapper_args__ = {"eager_defaults": True}


def pk() -> Mapped[int]:
    return mapped_column(BigInteger, primary_key=True, autoincrement=True)


def created() -> Mapped[datetime]:
    return mapped_column(DateTime(timezone=True), server_default=func.now(), nullable=False)


def updated() -> Mapped[datetime]:
    return mapped_column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False)


def jsonb(default: str = "{}") -> Mapped[dict]:
    return mapped_column(JSONB, server_default=text(f"'{default}'::jsonb"), nullable=False)


# ── 사용자 ─────────────────────────────────────────────────────────────
class User(Base):
    __tablename__ = "users"
    id: Mapped[int] = pk()
    email: Mapped[str | None] = mapped_column(String(320), unique=True)
    password_hash: Mapped[str | None] = mapped_column(String(255))
    apple_sub: Mapped[str | None] = mapped_column(String(255), unique=True)
    apple_refresh_token: Mapped[str | None] = mapped_column(Text)  # 탈퇴 시 revoke 용
    display_name: Mapped[str | None] = mapped_column(String(60))
    is_admin: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    tier: Mapped[str] = mapped_column(String(20), server_default="free")
    terms_agreed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    privacy_agreed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    age_confirmed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))  # 만 14세 이상 확인
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class RefreshToken(Base):
    __tablename__ = "refresh_tokens"
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()


class UserPreference(Base):
    __tablename__ = "user_preferences"
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    budget_min: Mapped[Decimal | None] = mapped_column(Money)
    budget_max: Mapped[Decimal | None] = mapped_column(Money)
    preferred_brands: Mapped[list] = jsonb("[]")
    excluded_brands: Mapped[list] = jsonb("[]")
    priorities: Mapped[list] = jsonb("[]")  # 예: ["price", "brand", "shipping"]
    personalization_enabled: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    save_history_enabled: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    updated_at: Mapped[datetime] = updated()


# ── 카탈로그 ───────────────────────────────────────────────────────────
class Category(Base):
    __tablename__ = "categories"
    id: Mapped[int] = pk()
    parent_id: Mapped[int | None] = mapped_column(ForeignKey("categories.id", ondelete="CASCADE"), index=True)
    slug: Mapped[str] = mapped_column(String(80), unique=True)
    name: Mapped[str] = mapped_column(String(80))
    icon: Mapped[str | None] = mapped_column(String(60))  # SF Symbol 이름
    search_keyword: Mapped[str | None] = mapped_column(String(120))  # 카테고리 탐색 시 공급처 검색어
    compare_attributes: Mapped[list] = jsonb("[]")  # [{key,label}] 카테고리별 비교 속성
    sort_order: Mapped[int] = mapped_column(Integer, server_default=text("0"))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class Brand(Base):
    __tablename__ = "brands"
    id: Mapped[int] = pk()
    name: Mapped[str] = mapped_column(String(120))
    normalized_name: Mapped[str] = mapped_column(String(120), unique=True)
    created_at: Mapped[datetime] = created()


class Provider(Base):
    __tablename__ = "providers"
    id: Mapped[int] = pk()
    code: Mapped[str] = mapped_column(String(40), unique=True)
    name: Mapped[str] = mapped_column(String(80))
    is_enabled: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    # 공급처별 데이터 이용 권한. providers/base.py 의 DataPolicy 참고
    data_policy: Mapped[dict] = jsonb()
    notes: Mapped[str | None] = mapped_column(Text)
    last_health_status: Mapped[str | None] = mapped_column(String(30))
    last_health_detail: Mapped[str | None] = mapped_column(Text)
    last_health_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class Product(Base):
    __tablename__ = "products"
    id: Mapped[int] = pk()
    category_id: Mapped[int | None] = mapped_column(ForeignKey("categories.id", ondelete="SET NULL"), index=True)
    brand_id: Mapped[int | None] = mapped_column(ForeignKey("brands.id", ondelete="SET NULL"), index=True)
    canonical_name: Mapped[str] = mapped_column(String(500))
    model_number: Mapped[str | None] = mapped_column(String(120), index=True)
    barcode: Mapped[str | None] = mapped_column(String(32), index=True)
    description: Mapped[str | None] = mapped_column(Text)
    attributes: Mapped[dict] = jsonb()
    representative_image_url: Mapped[str | None] = mapped_column(Text)
    # 동일 상품 식별 키. 확실할 때만 공급처 간 공유되고(gtin:/bm:), 아니면 오퍼 단위(offer:)로 고유.
    match_key: Mapped[str] = mapped_column(String(300), unique=True)
    source_category: Mapped[str | None] = mapped_column(String(300))  # 공급처 원본 카테고리 경로
    is_mock: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()

    brand: Mapped[Brand | None] = relationship(lazy="joined")
    offers: Mapped[list["ProductOffer"]] = relationship(back_populates="product", lazy="selectin")


class ProductVariant(Base):
    __tablename__ = "product_variants"
    id: Mapped[int] = pk()
    product_id: Mapped[int] = mapped_column(ForeignKey("products.id", ondelete="CASCADE"), index=True)
    sku: Mapped[str | None] = mapped_column(String(120))
    option_data: Mapped[dict] = jsonb()
    barcode: Mapped[str | None] = mapped_column(String(32))
    created_at: Mapped[datetime] = created()


class ProductOffer(Base):
    __tablename__ = "product_offers"
    __table_args__ = (
        UniqueConstraint("provider_id", "external_product_id", name="uq_offer_provider_external"),
        Index("ix_offers_product_price", "product_id", "price"),
    )
    id: Mapped[int] = pk()
    product_id: Mapped[int] = mapped_column(ForeignKey("products.id", ondelete="CASCADE"), index=True)
    variant_id: Mapped[int | None] = mapped_column(ForeignKey("product_variants.id", ondelete="SET NULL"))
    provider_id: Mapped[int] = mapped_column(ForeignKey("providers.id", ondelete="CASCADE"), index=True)
    external_product_id: Mapped[str] = mapped_column(String(200))
    external_variant_id: Mapped[str | None] = mapped_column(String(200))
    title: Mapped[str] = mapped_column(String(500))
    seller_name: Mapped[str | None] = mapped_column(String(200))
    price: Mapped[Decimal | None] = mapped_column(Money)  # None = 가격 확인 불가
    shipping_fee: Mapped[Decimal | None] = mapped_column(Money)  # None = 배송비 정보 없음
    discount_price: Mapped[Decimal | None] = mapped_column(Money)
    currency: Mapped[str] = mapped_column(String(3), server_default="KRW")
    option_data: Mapped[dict] = jsonb()
    product_url: Mapped[str] = mapped_column(Text)
    image_url: Mapped[str | None] = mapped_column(Text)  # 공급처 URL 을 그대로 참조(핫링크). 서버에 복제 저장하지 않는다
    availability_status: Mapped[str] = mapped_column(String(30), server_default="unknown")
    raw: Mapped[dict] = jsonb()  # 공급처 원본 응답(정규화 전)
    is_mock: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    data_updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()

    product: Mapped[Product] = relationship(back_populates="offers")
    provider: Mapped[Provider] = relationship(lazy="joined")


class ProviderSyncLog(Base):
    __tablename__ = "provider_sync_logs"
    id: Mapped[int] = pk()
    provider_id: Mapped[int] = mapped_column(ForeignKey("providers.id", ondelete="CASCADE"), index=True)
    operation: Mapped[str] = mapped_column(String(40))
    status: Mapped[str] = mapped_column(String(20))  # ok | error | skipped
    http_status: Mapped[int | None] = mapped_column(Integer)
    latency_ms: Mapped[int | None] = mapped_column(Integer)
    result_count: Mapped[int | None] = mapped_column(Integer)
    error: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = created()


class PriceHistory(Base):
    __tablename__ = "price_history"
    __table_args__ = (Index("ix_price_history_offer_time", "offer_id", "recorded_at"),)
    id: Mapped[int] = pk()
    offer_id: Mapped[int] = mapped_column(ForeignKey("product_offers.id", ondelete="CASCADE"))
    price: Mapped[Decimal] = mapped_column(Money)
    shipping_fee: Mapped[Decimal | None] = mapped_column(Money)
    discount_price: Mapped[Decimal | None] = mapped_column(Money)
    recorded_at: Mapped[datetime] = created()


class DataIssue(Base):
    """상품·가격 데이터 오류(관리자 페이지에서 확인)."""
    __tablename__ = "data_issues"
    id: Mapped[int] = pk()
    kind: Mapped[str] = mapped_column(String(20), index=True)  # product | price
    provider_code: Mapped[str | None] = mapped_column(String(40))
    offer_id: Mapped[int | None] = mapped_column(ForeignKey("product_offers.id", ondelete="SET NULL"))
    detail: Mapped[str] = mapped_column(Text)
    resolved: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    created_at: Mapped[datetime] = created()


# ── 사용자 활동 ────────────────────────────────────────────────────────
class Search(Base):
    __tablename__ = "searches"
    id: Mapped[int] = pk()
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(64), index=True)
    query: Mapped[str] = mapped_column(String(500))
    kind: Mapped[str] = mapped_column(String(20))  # keyword | ai | image | voice | category
    filters: Mapped[dict] = jsonb()
    result_count: Mapped[int] = mapped_column(Integer, server_default=text("0"))
    mode: Mapped[str | None] = mapped_column(String(20))  # ai: llm | rules
    latency_ms: Mapped[int | None] = mapped_column(Integer)
    error: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = created()


class Comparison(Base):
    __tablename__ = "comparisons"
    id: Mapped[int] = pk()
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(64), index=True)
    title: Mapped[str | None] = mapped_column(String(200))
    analysis: Mapped[dict] = jsonb()
    created_at: Mapped[datetime] = created()
    items: Mapped[list["ComparisonItem"]] = relationship(
        lazy="selectin", order_by="ComparisonItem.position", cascade="all, delete-orphan"
    )


class ComparisonItem(Base):
    __tablename__ = "comparison_items"
    __table_args__ = (UniqueConstraint("comparison_id", "product_id"),)
    id: Mapped[int] = pk()
    comparison_id: Mapped[int] = mapped_column(ForeignKey("comparisons.id", ondelete="CASCADE"), index=True)
    product_id: Mapped[int] = mapped_column(ForeignKey("products.id", ondelete="CASCADE"))
    position: Mapped[int] = mapped_column(Integer, server_default=text("0"))


class Wishlist(Base):
    __tablename__ = "wishlists"
    __table_args__ = (UniqueConstraint("user_id", "product_id"),)
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    product_id: Mapped[int] = mapped_column(ForeignKey("products.id", ondelete="CASCADE"))
    price_when_added: Mapped[Decimal | None] = mapped_column(Money)
    created_at: Mapped[datetime] = created()


class Coupon(Base):
    """사용자가 직접 등록한 쿠폰. 쇼핑몰에서 가져오지 않는다(가져올 수 있는 공식 경로가 없다)."""
    __tablename__ = "coupons"
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    mall: Mapped[str] = mapped_column(String(60), server_default="")  # 빈 값 = 쇼핑몰 구분 없이 적용
    name: Mapped[str] = mapped_column(String(80))
    kind: Mapped[str] = mapped_column(String(10))  # percent | amount
    value: Mapped[Decimal] = mapped_column(Money)
    min_order: Mapped[Decimal | None] = mapped_column(Money)
    max_discount: Mapped[Decimal | None] = mapped_column(Money)
    expires_on: Mapped[date | None] = mapped_column(Date)
    created_at: Mapped[datetime] = created()


class PriceAlert(Base):
    __tablename__ = "price_alerts"
    __table_args__ = (UniqueConstraint("user_id", "product_id"),)
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    product_id: Mapped[int] = mapped_column(ForeignKey("products.id", ondelete="CASCADE"), index=True)
    target_price: Mapped[Decimal] = mapped_column(Money)
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    status: Mapped[str] = mapped_column(String(20), server_default="watching")  # watching | triggered | unsupported
    last_price: Mapped[Decimal | None] = mapped_column(Money)
    last_checked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    triggered_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class AIConversation(Base):
    __tablename__ = "ai_conversations"
    id: Mapped[int] = pk()
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(64), index=True)
    title: Mapped[str | None] = mapped_column(String(200))
    state: Mapped[dict] = jsonb()  # 직전 의도(후속 질문 맥락)
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class AIMessage(Base):
    __tablename__ = "ai_messages"
    id: Mapped[int] = pk()
    conversation_id: Mapped[int] = mapped_column(ForeignKey("ai_conversations.id", ondelete="CASCADE"), index=True)
    role: Mapped[str] = mapped_column(String(20))  # user | assistant
    content: Mapped[str] = mapped_column(Text)
    payload: Mapped[dict] = jsonb()  # assistant: AgentResult 전체
    created_at: Mapped[datetime] = created()


class AffiliateClick(Base):
    __tablename__ = "affiliate_clicks"
    id: Mapped[int] = pk()
    offer_id: Mapped[int | None] = mapped_column(ForeignKey("product_offers.id", ondelete="SET NULL"), index=True)
    provider_id: Mapped[int | None] = mapped_column(ForeignKey("providers.id", ondelete="SET NULL"), index=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    device_id: Mapped[str | None] = mapped_column(String(64))
    is_affiliate: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    destination_url: Mapped[str] = mapped_column(Text)
    # 공급처 웹훅/리포트로 확인된 전환(확인 전에는 NULL)
    order_amount: Mapped[Decimal | None] = mapped_column(Money)
    commission: Mapped[Decimal | None] = mapped_column(Money)
    converted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()


class NotificationToken(Base):
    __tablename__ = "notification_tokens"
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token: Mapped[str] = mapped_column(String(200), unique=True)
    platform: Mapped[str] = mapped_column(String(10), server_default="ios")
    environment: Mapped[str] = mapped_column(String(12), server_default="production")  # sandbox | production
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class Plan(Base):
    """구독 요금제. 가격·한도는 관리자 페이지에서 변경."""
    __tablename__ = "plans"
    code: Mapped[str] = mapped_column(String(20), primary_key=True)  # free | plus | pro
    name: Mapped[str] = mapped_column(String(40))
    price_krw: Mapped[int] = mapped_column(Integer, server_default=text("0"))
    daily_ai_searches: Mapped[int] = mapped_column(Integer)
    max_wishlist: Mapped[int] = mapped_column(Integer)
    price_alerts_enabled: Mapped[bool] = mapped_column(Boolean, server_default=text("false"))
    features: Mapped[list] = jsonb("[]")
    apple_product_id: Mapped[str | None] = mapped_column(String(120))
    is_active: Mapped[bool] = mapped_column(Boolean, server_default=text("true"))
    sort_order: Mapped[int] = mapped_column(Integer, server_default=text("0"))


class Subscription(Base):
    __tablename__ = "subscriptions"
    id: Mapped[int] = pk()
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    plan_code: Mapped[str] = mapped_column(ForeignKey("plans.code"))
    status: Mapped[str] = mapped_column(String(20))  # active | expired | revoked
    store: Mapped[str] = mapped_column(String(20), server_default="app_store")
    original_transaction_id: Mapped[str | None] = mapped_column(String(100), unique=True)
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = created()
    updated_at: Mapped[datetime] = updated()


class UsageCounter(Base):
    __tablename__ = "usage_counters"
    subject: Mapped[str] = mapped_column(String(80), primary_key=True)  # "u:12" | "d:<device>" | "ip:<addr>"
    day: Mapped[date] = mapped_column(Date, primary_key=True)
    kind: Mapped[str] = mapped_column(String(20), primary_key=True)
    count: Mapped[int] = mapped_column(Integer, server_default=text("0"))


class AdminLog(Base):
    __tablename__ = "admin_logs"
    id: Mapped[int] = pk()
    admin_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"))
    action: Mapped[str] = mapped_column(String(80))
    target: Mapped[str | None] = mapped_column(String(200))
    detail: Mapped[dict] = jsonb()
    created_at: Mapped[datetime] = created()


class SystemSetting(Base):
    __tablename__ = "system_settings"
    key: Mapped[str] = mapped_column(String(80), primary_key=True)
    value: Mapped[dict] = jsonb()
    updated_at: Mapped[datetime] = updated()
