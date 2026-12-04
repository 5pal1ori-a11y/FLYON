"""애드픽 비즈 제휴몰 통합 검색 API (biz.adpick.co.kr).

키 하나로 여러 제휴 쇼핑몰(11번가, SSG, 하이마트, GS SHOP, Hmall, 롯데홈쇼핑, 풀무원, 교보문고)의 상품을 검색한다.
검색어 종류(식품·가전·뷰티·도서·생활)에 따라 부를 몰을 고른다(ROUTES).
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

# 검색어 종류별로 부를 몰(앞에서부터 최대 4곳, 장바구니 대조는 앞의 2곳).
# 실제 호출로 상품 검색이 되는 것을 확인한 몰만 넣었다(2026-12). SSG 결과에는 이마트몰 상품이 함께 나온다.
# 검색이 안 되거나 0건이던 몰: 이마트몰(단독), CJ 더 마켓, H패션몰, 더블유컨셉, 보리보리, 예스24, Adidas, 이유몰.
# 알리익스프레스(해외 직구)·리퍼연구소(리퍼 상품)·필웨이(중고 명품 포함)는 새 상품 가격 비교와 섞이면 오해를 줄 수 있어 넣지 않았다.
ROUTES: dict[str, tuple[str, ...]] = {
    "food": ("SSG", "11번가", "#풀무원", "GS SHOP"),
    "electronics": ("11번가", "하이마트 쇼핑몰", "SSG", "롯데홈쇼핑"),
    "beauty": ("11번가", "SSG", "롯데홈쇼핑", "GS SHOP"),  # 클리오는 응답이 12초쯤 걸려 제한 시간 안에 오지 않는다
    "book": ("교보문고", "11번가", "SSG"),
    "home": ("11번가", "SSG", "Hmall", "롯데홈쇼핑"),
    "general": ("11번가", "SSG", "GS SHOP", "롯데홈쇼핑"),
}
SUPPORTED_MALLS = tuple(dict.fromkeys(name for names in ROUTES.values() for name in names))
_ELECTRONICS = ("냉장고", "냉동고", "포트", "머신", "메이커", "그라인더", "청소기", "세탁기", "건조기", "노트북", "이어폰", "헤드폰", "헤드셋", "모니터", "밥솥", "에어프라이어", "전자레인지", "오븐",
                "커피머신", "커피메이커", "전기포트", "믹서", "블렌더", "선풍기", "서큘레이터", "가습기", "제습기", "공기청정기", "드라이기", "면도기",
                "에어컨", "히터", "난로", "태블릿", "스마트폰", "휴대폰", "핸드폰", "워치", "키보드", "마우스", "스피커", "카메라", "충전기", "배터리",
                "티비", "tv", "텔레비전", "프린터", "정수기", "인덕션", "식기세척기", "다리미", "안마기", "전동", "게임기", "공유기", "ssd", "usb")
_BEAUTY = ("화장품", "스킨", "로션", "크림", "세럼", "에센스", "앰플", "선크림", "파운데이션", "립스틱", "틴트", "마스카라", "아이섀도",
           "클렌징", "샴푸", "린스", "트리트먼트", "향수", "마스크팩", "바디워시", "핸드크림", "립밤")
_BOOK = ("도서", "소설", "만화책", "문제집", "참고서", "수험서", "에세이", "그림책", "동화책", "교재")
_FOOD = ("라면", "만두", "두부", "김치", "즉석밥", "햇반", "과자", "우유", "두유", "계란", "달걀", "삼겹살", "한우", "소고기", "돼지고기", "닭가슴살",
         "닭고기", "과일", "사과", "바나나", "딸기", "감귤", "포도", "커피", "원두", "생수", "음료", "주스", "탄산수", "콜라", "사이다", "녹차", "홍차",
         "참치", "스팸", "소시지", "치즈", "요거트", "요구르트", "버터", "식빵", "베이글", "떡볶이", "밀키트", "냉동", "간식", "견과", "아몬드",
         "초콜릿", "젤리", "사탕", "시리얼", "그래놀라", "소스", "간장", "고추장", "된장", "식용유", "참기름", "설탕", "소금", "후추", "파스타",
         "국수", "냉면", "우동", "반찬", "비타민", "영양제", "홍삼", "유산균", "오메가", "프로틴", "단백질", "콜라겐", "샐러드", "채소", "야채",
         "양파", "감자", "고구마", "버섯", "생선", "고등어", "연어", "새우", "오징어", "미역", "도시락", "볶음밥", "피자", "치킨", "돈까스", "핫도그",
         "떡갈비", "곰탕", "갈비탕", "찌개", "국밥", "카레", "짜장", "식품", "먹거리", "잡곡", "현미", "찹쌀", "밀가루", "식초", "시럽",
         "아이스크림", "빙수", "쿠키", "비스킷", "젓갈", "명란", "육포", "어묵", "맛살", "통조림", "즉석", "컵밥", "이유식", "분유")
_FOOD_TOKENS = {"쌀", "김", "빵", "떡", "면", "물", "국", "밥", "잼", "꿀", "죽", "귤", "무", "파", "콩", "깨", "회"}
_KNOWLEDGE_ROUTE = {"digital": "electronics", "appliances": "electronics", "food": "food", "beauty": "beauty",
                    "furniture": "home", "living": "home", "fashion": "home"}


def route_for(keyword: str) -> str:
    """검색어가 어떤 종류인지(식품·가전·뷰티·도서·생활·일반). 모르면 general."""
    text = keyword.lower()
    squashed = text.replace(" ", "")
    if any(w in squashed for w in _ELECTRONICS):  # '김치냉장고'·'커피머신'이 식품으로 가지 않게 먼저 본다
        return "electronics"
    if any(w in squashed for w in _BOOK):
        return "book"
    if any(w in squashed for w in _FOOD) or any(t in _FOOD_TOKENS for t in text.split()):
        return "food"
    if any(w in squashed for w in _BEAUTY):
        return "beauty"
    from ..ai import knowledge  # 순환 import 를 피하려고 여기서 불러온다
    found = knowledge.type_for_keyword(keyword)
    return _KNOWLEDGE_ROUTE.get(found.category, "general") if found else "general"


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

    async def malls(self, keyword: str = "") -> list[dict]:
        """이 검색어로 부를 몰(최대 4곳). 몰 목록은 6시간 동안 재사용한다.

        ADPICK_MALLS 를 직접 지정하면 검색어와 상관없이 그 몰만 쓴다. 비워 두면 검색어 종류에 맞는 몰을 고른다.
        """
        if not self._malls or time.monotonic() - self._malls_at > MALLS_TTL:
            data = (await self._get("malls")).get("data") or []
            self._malls = [m for m in data if m.get("cp_code")]
            self._malls_at = time.monotonic()
        by_name = {str(m.get("name", "")).strip(): m for m in self._malls}
        fixed = [n.strip() for n in get_settings().adpick_malls.split(",") if n.strip()]
        wanted = fixed or ROUTES[route_for(keyword)]
        picked = [by_name[n] for n in wanted if n in by_name and by_name[n]["cp_code"] not in self._unsupported]
        if not fixed and len(picked) < 2:  # 종류별 몰이 목록에서 빠졌으면 일반 몰로 채운다
            picked += [by_name[n] for n in ROUTES["general"] if n in by_name and by_name[n] not in picked
                       and by_name[n]["cp_code"] not in self._unsupported]
        return picked[:MAX_CONCURRENT]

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
        if not any(found.values()) and pending:
            # 답한 몰은 0건이고 아직 답하지 않은 몰이 있다. '상품 없음'으로 단정(그리고 캐시)하지 않는다.
            raise ProviderError("애드픽 API 응답 시간 초과")
        return found

    async def search_products(self, query: SearchQuery) -> list[RawOffer]:
        started = time.monotonic()
        words = query.keyword.split()
        # 한글 두 단어("무선 이어폰")는 붙여 써야 결과가 나온다. 그 밖에는 사용자가 쓴 그대로 찾는다.
        joined = len(words) == 2 and all(re.fullmatch(r"[가-힣]+", w) for w in words)
        keyword = "".join(words) if joined else " ".join(words)
        malls = await self.malls(query.keyword)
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
