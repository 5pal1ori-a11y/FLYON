"""장바구니 캡처(글자 인식 결과) 분석, 같은 상품 찾기, 쿠폰 적용가 계산.

사진은 서버로 오지 않는다. 앱이 기기에서 읽은 글자만 받는다.
글자만으로 하는 분석이라 틀릴 수 있으므로, 앱은 분석 결과를 사용자가 고친 뒤에 최저가를 찾게 한다.
"""
import re
from dataclasses import dataclass
from datetime import date
from decimal import ROUND_FLOOR, Decimal

from .ai import knowledge
from .ai.scoring import ACCESSORY_WORDS
from .catalog import extract_model_number, norm
from .models import Coupon

MAX_ITEMS = 15

_PRICE = re.compile(r"(\d{1,3}(?:,\d{3})+|\d{3,7})\s*원")
_QUANTITY = re.compile(r"(?:수량\s*[:：]?\s*(\d{1,2})\b|^\s*(\d{1,2})\s*개\s*$)")
_UNIT = re.compile(r"(\d+(?:\.\d+)?)\s*(kg|g|ml|l|리터|개입|개|매|입|봉|팩|롤|정|캡슐|포|병|캔)", re.I)
# 상품명이 아닌 화면 글자(버튼·안내·합계)
_UI_WORDS = [
    "장바구니", "주문", "결제", "배송", "쿠폰", "적립", "포인트", "합계", "총 ", "총금액", "선택", "삭제", "옵션", "수량", "변경",
    "도착", "품절", "구매", "담기", "찜", "최근", "혜택", "할인", "카드", "무이자", "전체", "바로", "로그인", "검색", "홈", "마이",
    "카테고리", "판매자", "출고", "보장", "예정", "이상", "이하", "남음", "한정", "원 ", "상품금액", "상품 금액", "예상",
]
_NOISE = re.compile(r"^[\d\s:.,%/\-~()원+x×*]+$")


@dataclass
class CartLine:
    name: str
    price: int | None = None
    quantity: int = 1


def _is_name(line: str) -> bool:
    if len(line) < 5 or _NOISE.match(line) or _PRICE.search(line):
        return False
    if sum(1 for c in line if "가" <= c <= "힣" or c.isalpha()) < 4:
        return False
    return not any(w in line for w in _UI_WORDS)


def parse_cart_text(text: str) -> list[CartLine]:
    """캡처에서 읽은 줄들을 (상품명, 가격, 수량)으로 묶는다. 상품명 뒤에 나오는 가격 가운데 가장 낮은 값을 판매가로 본다."""
    lines = [re.sub(r"\s+", " ", raw).strip() for raw in text.splitlines()]
    lines = [line for line in lines if line]
    items: list[CartLine] = []
    current: CartLine | None = None
    name_lines = 0
    for line in lines:
        if _is_name(line):
            if current is not None and current.price is None and name_lines < 2:
                current.name = f"{current.name} {line}"  # 두 줄로 나뉜 상품명
                name_lines += 1
                continue
            if current is not None and current.price is not None:
                items.append(current)
            current, name_lines = CartLine(name=line), 1
            continue
        if current is None:
            continue
        quantity = _QUANTITY.search(line)
        if quantity:
            current.quantity = max(1, min(int(quantity.group(1) or quantity.group(2)), 99))
            continue
        if "배송" in line or "적립" in line or "쿠폰" in line:  # 배송비·적립금은 상품 가격이 아니다
            continue
        for found in _PRICE.findall(line):
            value = int(found.replace(",", ""))
            if value >= 100 and (current.price is None or value < current.price):
                current.price = value
    if current is not None and current.price is not None:
        items.append(current)
    return [CartLine(name=i.name[:200], price=i.price, quantity=i.quantity) for i in items[:MAX_ITEMS]]


def _clean(name: str) -> str:
    name = re.sub(r"\[[^\]]*\]|\([^)]*\)|【[^】]*】", " ", name)
    return re.sub(r"\s+", " ", name).strip()


def search_keyword(name: str) -> str:
    """상품명에서 검색어를 만든다. 모델번호가 있으면 그것으로, 없으면 앞쪽 핵심 단어 몇 개로 찾는다."""
    cleaned = _clean(name)
    model = extract_model_number(cleaned)
    if model:
        return model
    words = [w for w in cleaned.split() if not _UNIT.fullmatch(w) and not re.fullmatch(r"[\d.,+x×*/-]+", w) and len(w) > 1]
    found = knowledge.find_product_type(cleaned)
    brands = knowledge.find_brands(cleaned)
    if found and brands:
        return f"{brands[0]} {found.type.keyword}"
    return " ".join(words[:3]) or cleaned[:30]


def _tokens(name: str) -> set[str]:
    return {norm(w) for w in _clean(name).split() if len(norm(w)) > 1}


def _units(name: str) -> set[str]:
    return {f"{float(n):g}{u.lower()}" for n, u in _UNIT.findall(name)}


# 본품이 아닌 상품(부속·중고)을 가리키는 말. 장바구니 상품명에 없는데 후보에만 있으면 다른 상품으로 본다.
_NOT_MAIN = [*ACCESSORY_WORDS, "단품", "중고", "유닛", "키트", "이어후크", "후크", "리퍼", "전시", "반품", "렌탈", "대여"]


def similarity(wanted: str, title: str) -> tuple[str | None, str | None]:
    """(같은 상품일 가능성, 주의 문구). 가능성: same(모델번호 일치) | similar(이름이 많이 겹침) | None(다른 상품)."""
    caution = None
    if any(w in title and w not in wanted for w in _NOT_MAIN):
        return None, None
    wanted_units, title_units = _units(wanted), _units(title)
    if wanted_units and title_units and wanted_units != title_units:
        caution = "용량·수량이 다를 수 있어요"
    model_a, model_b = extract_model_number(_clean(wanted)), extract_model_number(_clean(title))
    if model_a and model_a == model_b:
        return "same", caution
    a, title_n = _tokens(wanted), norm(title)
    if not a:
        return None, None
    hit = sum(1 for t in a if t in title_n) / len(a)
    if hit >= 0.6 and not (model_a and model_b and model_a != model_b):
        return "similar", caution
    return None, None


# ── 쿠폰 ───────────────────────────────────────────────────────────────
MALLS = ["11번가", "SSG", "이마트", "쿠팡", "컬리", "G마켓", "옥션", "롯데온", "롯데홈쇼핑", "네이버", "카카오", "무신사", "올리브영",
         "오늘의집", "하이마트", "GS SHOP", "Hmall", "위메프", "티몬", "토스", "알리익스프레스", "CJ온스타일", "홈플러스", "다이소"]
_MALL_ALIASES = {"쓱": "SSG", "신세계": "SSG", "에스에스지": "SSG", "지마켓": "G마켓", "gmarket": "G마켓", "11st": "11번가", "지에스샵": "GS SHOP",
                 "gs샵": "GS SHOP", "gsshop": "GS SHOP", "현대hmall": "Hmall", "마켓컬리": "컬리", "kurly": "컬리", "coupang": "쿠팡", "emart": "이마트"}
_MONEY = re.compile(r"(?:(\d+)\s*만)?\s*(?:(\d+)\s*천)?\s*(?:(\d{1,3}(?:,\d{3})+|\d+))?\s*원")


def _won(text: str) -> int | None:
    m = _MONEY.search(text)
    if not m or not any(m.groups()):
        return None
    total = int(m.group(1) or 0) * 10000 + int(m.group(2) or 0) * 1000
    total += int(m.group(3).replace(",", "")) if m.group(3) else 0
    return total or None


def find_mall(text: str) -> str | None:
    squashed = norm(text)
    for alias, mall in _MALL_ALIASES.items():
        if norm(alias) in squashed:
            return mall
    return next((m for m in MALLS if norm(m) in squashed), None)


def parse_coupon_text(text: str, today: date | None = None) -> dict:
    """쿠폰 캡처에서 읽은 글자로 등록 양식을 미리 채운다. 못 읽은 값은 None 으로 두고 사용자가 채운다."""
    today = today or date.today()
    flat = re.sub(r"\s+", " ", text)
    draft: dict = {"mall": find_mall(flat), "name": None, "kind": None, "value": None, "min_order": None, "max_discount": None, "expires_on": None}
    minimum = re.search(r"((?:\d+\s*만\s*)?(?:\d+\s*천\s*)?[\d,]*\s*원)\s*이상", flat)
    if minimum:
        draft["min_order"] = _won(minimum.group(1))
    maximum = re.search(r"최대\s*((?:\d+\s*만\s*)?(?:\d+\s*천\s*)?[\d,]*\s*원)", flat)
    if maximum:
        draft["max_discount"] = _won(maximum.group(1))
    percent = re.search(r"(\d{1,2})\s*%", flat)
    if percent:
        draft["kind"], draft["value"] = "percent", int(percent.group(1))
    else:
        rest = flat
        for m in (minimum, maximum):
            if m:
                rest = rest.replace(m.group(0), " ")
        amount = _won(rest)
        if amount:
            draft["kind"], draft["value"] = "amount", amount
    full = re.search(r"(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})", flat)
    short = re.search(r"(\d{1,2})\s*[./월]\s*(\d{1,2})\s*일?\s*(?:까지|만료|종료|\d{1,2}:\d{2})", flat)
    try:
        if full:
            draft["expires_on"] = date(int(full.group(1)), int(full.group(2)), int(full.group(3)))
        elif short:
            day = date(today.year, int(short.group(1)), int(short.group(2)))
            draft["expires_on"] = day if day >= today else day.replace(year=today.year + 1)
    except ValueError:
        pass
    for line in text.splitlines():
        line = line.strip()
        if "쿠폰" in line and 3 <= len(line) <= 40:
            draft["name"] = line
            break
    return draft


def coupon_discount(coupon: Coupon, seller: str | None, price: Decimal, today: date | None = None) -> Decimal:
    """이 쿠폰으로 이 판매처의 이 가격에서 깎이는 금액. 쓸 수 없으면 0."""
    today = today or date.today()
    if coupon.expires_on is not None and coupon.expires_on < today:
        return Decimal(0)
    if coupon.mall and norm(coupon.mall) not in norm(seller) and norm(seller) not in norm(coupon.mall):
        return Decimal(0)
    if coupon.mall and not norm(seller):
        return Decimal(0)
    if coupon.min_order is not None and price < coupon.min_order:
        return Decimal(0)
    if coupon.kind == "percent":
        off = (price * coupon.value / 100).quantize(Decimal(1), rounding=ROUND_FLOOR)
        if coupon.max_discount is not None:
            off = min(off, coupon.max_discount)
    else:
        off = coupon.value
    return max(Decimal(0), min(off, price))


def best_coupon(coupons: list[Coupon], seller: str | None, price: Decimal) -> tuple[Coupon | None, Decimal]:
    best, best_off = None, Decimal(0)
    for coupon in coupons:
        off = coupon_discount(coupon, seller, price)
        if off > best_off:
            best, best_off = coupon, off
    return best, best_off
