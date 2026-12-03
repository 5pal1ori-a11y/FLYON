"""쿠팡 파트너스 Open API.

파트너스 최종 승인 후 발급되는 Access/Secret Key 가 있어야 동작한다.
인증: Authorization: CEA algorithm=HmacSHA256, access-key=…, signed-date=yyMMddTHHmmssZ, signature=…
  signature = HMAC-SHA256(secret, signed-date + METHOD + path + query)
엔드포인트·필드는 docs/PROVIDERS.md 의 조사 결과를 따른다. 공식 문서(로그인 필요)를 직접 대조하지 못했으므로
키를 발급받은 뒤 관리자 페이지 > API 연결 상태에서 실제 호출이 성공하는지 먼저 확인해야 한다.
경로가 다르면 COUPANG_API_BASE_PATH 환경 변수로 바꿀 수 있다.
"""
import hashlib
import hmac
from datetime import UTC, datetime
from decimal import Decimal, InvalidOperation
from urllib.parse import urlencode

import httpx

from ..config import get_settings
from .base import DataPolicy, ProviderAdapter, ProviderError, ProviderNotConfigured, RawOffer, SearchQuery

DOMAIN = "https://api-gateway.coupang.com"


def _path(suffix: str) -> str:
    return get_settings().coupang_api_base_path.rstrip("/") + suffix


def sign(method: str, path: str, query: str, access_key: str, secret_key: str, now: datetime | None = None) -> str:
    signed_date = (now or datetime.now(UTC)).strftime("%y%m%dT%H%M%SZ")
    message = signed_date + method + path + query
    signature = hmac.new(secret_key.encode(), message.encode(), hashlib.sha256).hexdigest()
    return f"CEA algorithm=HmacSHA256, access-key={access_key}, signed-date={signed_date}, signature={signature}"


class CoupangPartnersProvider(ProviderAdapter):
    code = "coupang_partners"
    name = "쿠팡"
    default_policy = DataPolicy(
        retention_hours=1,
        cache_seconds=3600,      # 검색 API 호출 한도가 낮아 캐시가 필수(캐싱 허용 범위는 약관 확인 필요)
        price_tracking=False,
        price_history=False,
        image_use="hotlink",
        ai_analysis=False,
        affiliate=True,
        attribution="쿠팡 파트너스",
        rate_limit_per_hour=10,  # 출처마다 다름(시간당 10회~분당 50회). 가장 보수적인 값으로 시작
    )
    notes = "쿠팡 파트너스 활동의 일환으로 구매 시 일정액의 수수료를 제공받습니다."

    def __init__(self, client: httpx.AsyncClient | None = None):
        self._client = client

    @property
    def configured(self) -> bool:
        s = get_settings()
        return bool(s.coupang_access_key and s.coupang_secret_key)

    async def _request(self, method: str, path: str, *, params: dict | None = None, json: dict | None = None) -> dict:
        if not self.configured:
            raise ProviderNotConfigured("COUPANG_ACCESS_KEY / COUPANG_SECRET_KEY 가 설정되지 않았습니다.")
        s = get_settings()
        query = urlencode(params or {})
        headers = {
            "Authorization": sign(method, path, query, s.coupang_access_key, s.coupang_secret_key),
            "Content-Type": "application/json;charset=UTF-8",
        }
        url = f"{DOMAIN}{path}" + (f"?{query}" if query else "")
        client = self._client or httpx.AsyncClient(timeout=8.0)
        try:
            resp = await client.request(method, url, headers=headers, json=json)
        except httpx.HTTPError as exc:
            raise ProviderError(f"쿠팡 파트너스 API 연결 실패: {exc.__class__.__name__}") from exc
        finally:
            if self._client is None:
                await client.aclose()
        if resp.status_code == 429:
            raise ProviderError("쿠팡 파트너스 API 호출 한도 초과(429)", http_status=429)
        if resp.status_code != 200:
            raise ProviderError(f"쿠팡 파트너스 API 오류 {resp.status_code}", http_status=resp.status_code)
        body = resp.json()
        if str(body.get("rCode", "0")) != "0":
            raise ProviderError(f"쿠팡 파트너스 API 오류 {body.get('rCode')} {body.get('rMessage', '')}".strip())
        return body

    async def search_products(self, query: SearchQuery) -> list[RawOffer]:
        params = {"keyword": query.keyword, "limit": max(1, min(query.limit, 10))}
        sub_id = get_settings().coupang_sub_id
        if sub_id:
            params["subId"] = sub_id
        offers = self.normalize_response(await self._request("GET", _path("/products/search"), params=params))
        if query.price_min is not None:
            offers = [o for o in offers if o.price is not None and o.price >= query.price_min]
        if query.price_max is not None:
            offers = [o for o in offers if o.price is not None and o.price <= query.price_max]
        return offers

    def normalize_response(self, payload: dict) -> list[RawOffer]:
        now = datetime.now(UTC)
        data = payload.get("data") or {}
        items = data.get("productData") if isinstance(data, dict) else data
        offers: list[RawOffer] = []
        for item in items or []:
            product_id = str(item.get("productId") or "").strip()
            url = (item.get("productUrl") or "").strip()
            title = (item.get("productName") or "").strip()
            if not product_id or not url or not title:
                continue
            try:
                price = Decimal(str(item.get("productPrice")))
                price = price if price > 0 else None
            except (InvalidOperation, TypeError):
                price = None
            free = item.get("isFreeShipping")
            offers.append(RawOffer(
                provider_code=self.code,
                external_id=product_id,
                title=title,
                product_url=url,  # 이미 파트너스 추적 링크
                price=price,
                image_url=item.get("productImage") or None,
                seller_name="쿠팡",
                category_path=[c for c in [item.get("categoryName")] if c],
                shipping_fee=Decimal(0) if free is True else None,
                option_data={"rocket": True} if item.get("isRocket") else {},
                fetched_at=now,
                raw=item,
            ))
        return offers

    async def generate_affiliate_link(self, product_url: str) -> str | None:
        if "coupang.com" not in product_url:
            return None
        if "link.coupang.com" in product_url:
            return product_url
        body: dict = {"coupangUrls": [product_url]}
        sub_id = get_settings().coupang_sub_id
        if sub_id:
            body["subId"] = sub_id
        data = (await self._request("POST", _path("/deeplink"), json=body)).get("data") or []
        return (data[0].get("shortenUrl") or data[0].get("landingUrl")) if data else None
