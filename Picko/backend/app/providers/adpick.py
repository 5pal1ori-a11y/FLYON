"""애드픽 비즈 제휴몰 통합 검색 API (biz.adpick.co.kr).

키 하나로 여러 제휴 쇼핑몰(11번가, SSG, 하이마트, GS SHOP, Hmall, 롯데홈쇼핑 등)의 상품을 검색한다.
  GET /api/{key}/malls                      제휴몰 목록
  GET /api/{key}/search?q=…&cp_code=…&limit=…  몰 하나에서 상품 검색(몰을 지정하지 않으면 몰마다 1개씩만 온다)
응답 상품 필드: title, price, photo, cp_code, cp_name, commissionlink (상품 고유 ID·배송비·재고 정보는 없다)

실제 호출로 확인한 동작(2026-12): 몰 지정 검색은 최대 20개, 검색을 지원하지 않는 몰은 400 MALL_SEARCH_UNSUPPORTED,
띄어 쓴 긴 검색어는 몰에 따라 0건이 나온다. "무선 이어폰"처럼 띄어 쓴 말은 붙여 써야("무선이어폰") 결과가 나온다. 호출 한 번에 3~8초가 걸리고,
20초 안에 17번쯤 부르면 한동안 429 가 왔다(70초에 16번은 괜찮았다). 정확한 한도는 문서로 확인하지 못해
분당 호출 수를 ADPICK_CALLS_PER_MINUTE(기본 12)로 스스로 제한하고, 검색 한 번에 몰 4곳까지만 부른다. 공식 문서·약관은 로그인 뒤에만 볼 수 있어 직접 대조하지 못했다.
그래서 데이터 정책은 가장 보수적인 값으로 두었다(docs/PROVIDERS.md).
키는 URL 경로에 들어가므로 URL 을 로그·오류 메시지에 남기지 않는다.
"""
import asyncio
import hashlib
import html
import logging
import re
import time
from datetime import UTC, datetime
from decimal import Decimal, InvalidOperation

import httpx

from ..config import get_settings
from .base import DataPolicy, ProviderAdapter, ProviderError, ProviderNotConfigured, RawOffer, SearchQuery

DOMAIN = "https://biz.adpick.co.kr"
MALLS_TTL = 6 * 3600
PER_MALL_LIMIT = 20
TIME_BUDGET = 8.5  # 초. 통합 검색의 공급처 제한 시간(10초) 안에 끝낸다
MAX_CONCURRENT = 4
SOFT_BUDGET = 4.0   # 초. 이 시간 안에 상품이 충분히 모이면 바로 응답한다
ENOUGH_OFFERS = 12

logging.getLogger("httpx").setLevel(logging.WARNING)  # 요청 URL(키 포함)이 INFO 로그에 남지 않게 한다


class AdpickProvider(ProviderAdapter):
    code = "adpick"
    name = "애드픽 제휴몰"
    default_policy = DataPolicy(
        retention_hours=1,
        cache_seconds=3600,
        price_tracking=False,
        price_history=False,
        image_use="hotlink",
        ai_analysis=False,
        affiliate=True,
        attribution="애드픽",
    )
    notes = "제휴 링크를 통해 구매하면 일정액의 수수료를 제공받을 수 있습니다."

    def __init__(self, client: httpx.AsyncClient | None = None):
        self._client = client
        self._malls: list[dict] = []
        self._malls_at = 0.0
        self._unsupported: set[str] = set()
        self._calls: list[float] = []
        self._slots = asyncio.Semaphore(MAX_CONCURRENT)

    @property
    def configured(self) -> bool:
        s = get_settings()
        return bool(s.adpick_key or (s.adpick_proxy_url and s.adpick_proxy_token))

    async def _get(self, path: str, params: dict | None = None) -> dict:
        s = get_settings()
        if not self.configured:
            raise ProviderNotConfigured("ADPICK_KEY 가 설정되지 않았습니다.")
        if s.adpick_proxy_url and s.adpick_proxy_token:
            url, headers = f"{s.adpick_proxy_url.rstrip('/')}/{path}", {"X-Picko-Proxy": s.adpick_proxy_token}
        else:
            url, headers = f"{DOMAIN}/api/{s.adpick_key}/{path}", {}
        now = time.monotonic()
        self._calls = [t for t in self._calls if now - t < 60]
        if len(self._calls) >= s.adpick_calls_per_minute:
            raise ProviderError("애드픽 API 호출을 잠시 쉬는 중입니다(분당 한도 보호).", http_status=429)
        self._calls.append(now)
        client = self._client or httpx.AsyncClient(timeout=9.0)
        try:
            async with self._slots:
                resp = await client.get(url, params=params, headers=headers)
        except httpx.HTTPError as exc:
            raise ProviderError(f"애드픽 API 연결 실패: {exc.__class__.__name__}") from None
        finally:
            if self._client is None:
                await client.aclose()
        try:
            body = resp.json()
        except ValueError:
            raise ProviderError(f"애드픽 API 오류 {resp.status_code}", http_status=resp.status_code) from None
        if resp.status_code == 429:
            raise ProviderError("애드픽 API 호출 한도 초과(429)", http_status=429)
        if resp.status_code != 200 or not body.get("success"):
            code = body.get("error_code") or resp.status_code
            raise ProviderError(f"애드픽 API 오류 {code}", http_status=resp.status_code)
        return body

    async def malls(self) -> list[dict]:
        """검색 대상 몰(설정한 이름 순서). 목록은 6시간 동안 재사용한다."""
        if not self._malls or time.monotonic() - self._malls_at > MALLS_TTL:
            data = (await self._get("malls")).get("data") or []
            by_name = {str(m.get("name", "")).strip(): m for m in data if m.get("cp_code")}
            wanted = [n.strip() for n in get_settings().adpick_malls.split(",") if n.strip()]
            self._malls = [by_name[n] for n in wanted if n in by_name][:MAX_CONCURRENT]
            self._malls_at = time.monotonic()
        return [m for m in self._malls if m["cp_code"] not in self._unsupported]

    async def _search_mall(self, mall: dict, keyword: str) -> list[RawOffer]:
        try:
            body = await self._get("search", {"q": keyword, "cp_code": mall["cp_code"], "limit": PER_MALL_LIMIT})
        except ProviderError as exc:
            if "MALL_SEARCH_UNSUPPORTED" in str(exc):
                self._unsupported.add(mall["cp_code"])
                return []
            raise
        return self.normalize_response(body)

    async def _search_malls(self, malls: list[dict], keyword: str, budget: float) -> dict[str, list[RawOffer]]:
        """몰별로 동시에 찾는다. 시간 예산 안에 답한 몰의 결과만 쓴다(느린 몰 하나가 전체를 막지 않게)."""
        if not malls or budget <= 0:
            return {}
        tasks = {asyncio.create_task(self._search_mall(m, keyword)): m["cp_code"] for m in malls}
        # 빨리 답한 몰만으로 상품이 충분하면 느린 몰(8초까지 걸린다)을 기다리지 않는다
        done, pending = await asyncio.wait(tasks, timeout=min(budget, SOFT_BUDGET))
        enough = sum(len(t.result()) for t in done if t.exception() is None) >= ENOUGH_OFFERS
        if pending and not enough:
            more, pending = await asyncio.wait(pending, timeout=max(budget - SOFT_BUDGET, 0))
            done |= more
        for task in pending:
            task.cancel()
        found = {tasks[t]: t.result() for t in done if t.exception() is None}
        errors = [t.exception() for t in done if t.exception() is not None]
        if not found and errors:  # 답한 몰이 하나도 없을 때만 장애로 본다
            raise errors[0]
        if not found and pending:
            raise ProviderError("애드픽 API 응답 시간 초과")
        return found

    async def search_products(self, query: SearchQuery) -> list[RawOffer]:
        started = time.monotonic()
        words = query.keyword.split()
        # 한글 두 단어("무선 이어폰")는 붙여 써야 결과가 나온다. 그 밖에는 사용자가 쓴 그대로 찾는다.
        joined = len(words) == 2 and all(re.fullmatch(r"[가-힣]+", w) for w in words)
        keyword = "".join(words) if joined else " ".join(words)
        malls = await self.malls()
        if query.breadth == "narrow":
            malls = malls[:2]
        found = await self._search_malls(malls, keyword, TIME_BUDGET - (time.monotonic() - started))
        remaining = TIME_BUDGET - (time.monotonic() - started)
        empty = [m for m in malls if not found.get(m["cp_code"]) and m["cp_code"] not in self._unsupported]
        if query.breadth != "narrow" and len(words) > 1 and empty and remaining > 3.5 and not any(found.values()):
            # 하나도 없으면 핵심 단어(마지막 단어)로 한 번 더 찾고, 원래 단어가 많이 든 상품을 앞에 둔다.
            try:
                retry = await self._search_malls(empty[:2], words[-1], remaining)
            except ProviderError:
                retry = {}
            for code, items in retry.items():
                found[code] = sorted(items, key=lambda o: -sum(w in o.title for w in words))
        # 몰별 결과를 번갈아 섞어 한 몰이 앞자리를 독차지하지 않게 한다
        lists = [found[m["cp_code"]] for m in malls if found.get(m["cp_code"])]
        offers: list[RawOffer] = []
        for i in range(max((len(r) for r in lists), default=0)):
            offers += [r[i] for r in lists if i < len(r)]
        if query.price_min is not None:
            offers = [o for o in offers if o.price is not None and o.price >= query.price_min]
        if query.price_max is not None:
            offers = [o for o in offers if o.price is not None and o.price <= query.price_max]
        if query.sort == "price_asc":
            offers.sort(key=lambda o: (o.price is None, o.price or 0))
        elif query.sort == "price_desc":
            offers.sort(key=lambda o: (o.price is None, -(o.price or 0)))
        start = (max(query.page, 1) - 1) * query.limit
        return offers[start:start + query.limit]

    def normalize_response(self, payload: dict) -> list[RawOffer]:
        now = datetime.now(UTC)
        offers: list[RawOffer] = []
        data = payload.get("data")
        for item in data if isinstance(data, list) else []:
            title = html.unescape(str(item.get("title") or "")).strip()
            url = str(item.get("commissionlink") or "").strip()
            mall = str(item.get("cp_code") or "").strip()
            if not title or not mall or not url.startswith("https://"):
                continue
            try:
                price = Decimal(str(item.get("price")).replace(",", ""))
                price = price if price > 0 else None
            except (InvalidOperation, TypeError):
                price = None
            photo = str(item.get("photo") or "").strip()
            offers.append(RawOffer(
                provider_code=self.code,
                # 상품 고유 ID 를 주지 않아 '몰 + 상품명'으로 만든다(같은 상품은 다시 검색해도 같은 값)
                external_id=hashlib.sha1(f"{mall}|{title}".encode()).hexdigest()[:20],
                title=title,
                product_url=url,  # 애드픽 추적 링크. 판매처 상품 페이지로 이동한다
                price=price,
                image_url=photo if photo.startswith("https://") else None,
                seller_name=str(item.get("cp_name") or "").strip() or None,
                fetched_at=now,
                raw={k: item.get(k) for k in ("title", "price", "cp_code", "cp_name")},
            ))
        return offers
