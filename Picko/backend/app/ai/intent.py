"""구매 의도(Intent) 스키마와 규칙 기반 파서.

LLM 이 설정되어 있으면 llm.py 가 같은 스키마로 구조화 출력을 만들고,
없거나 실패하면 여기의 규칙 기반 파서가 동작한다(예산·정렬·용도 등 명시적 표현만 추출).
"""
import re

from pydantic import BaseModel, Field


class Intent(BaseModel):
    is_shopping_request: bool = Field(default=True, description="상품을 찾거나 비교하려는 요청인가")
    search_keyword: str = Field(default="", description="쇼핑몰 검색창에 넣을 핵심 검색어. 예: '무선 이어폰'. 예산·수식어·요청 문구는 빼고 상품을 나타내는 명사만")
    product_type: str | None = Field(default=None, description="상품 유형. 예: 무선 이어폰")
    category: str | None = Field(default=None, description="digital, appliances, fashion, beauty, food, living, furniture, sports, baby-kids, pets, car, hobby, etc 중 하나")
    budget_min: int | None = Field(default=None, description="최소 예산(원)")
    budget_max: int | None = Field(default=None, description="최대 예산(원)")
    purpose: str | None = Field(default=None, description="사용 목적. 예: 선물, 운동용, 자취")
    target_user: str | None = Field(default=None, description="사용할 사람. 예: 부모님")
    priorities: list[str] = Field(default_factory=list, description="중요하게 보는 조건. price, brand, shipping, usability, comfort, reliability, design, performance, portability 중에서")
    brands: list[str] = Field(default_factory=list, description="사용자가 직접 언급한 선호 브랜드")
    exclude_brands: list[str] = Field(default_factory=list)
    must_keywords: list[str] = Field(default_factory=list, description="상품명에 반드시 들어가야 할 단어(사용자가 명시한 것만)")
    exclude_keywords: list[str] = Field(default_factory=list, description="제외할 단어. 예: 케이스")
    sort: str | None = Field(default=None, description="price_asc | price_desc | None")
    needs_clarification: bool = Field(default=False, description="어떤 상품인지 특정할 수 없어 되물어야 하는가")
    clarifying_question: str | None = Field(default=None, description="되물을 질문(한국어 한 문장)")


_NUM = r"(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)"
_UNIT = r"(천\s*만\s*원?|백\s*만\s*원?|만\s*원|만|천\s*원|천|원)"
_BUDGET = re.compile(_NUM + r"\s*" + _UNIT + r"\s*(대|이하|미만|이내|안쪽|까지|아래|밑|이상|부터|넘는|초과)?")
_RANGE = re.compile(_NUM + r"\s*(?:" + _UNIT + r")?\s*(?:~|-|에서|부터)\s*" + _NUM + r"\s*" + _UNIT + r"\s*(?:사이|까지)?")

_STOP_PHRASES = [
    "추천해 주세요", "추천해주세요", "추천해 줘", "추천해줘", "추천 좀", "추천좀", "추천",
    "찾아 주세요", "찾아주세요", "찾아 줘", "찾아줘", "비교해 주세요", "비교해주세요", "비교해 줘", "비교해줘", "비교",
    "알려 주세요", "알려주세요", "알려 줘", "알려줘", "보여 줘", "보여줘", "골라 줘", "골라줘",
    "사고 싶어요", "사고 싶어", "사고싶어", "살까", "살 건데", "살건데", "구매하려고", "사려고", "하는데",
    "뭐가 좋아", "뭐가 좋을까", "어떤 게 좋아", "있을까", "있어", "해 줘", "해줘", "주세요", "좀",
    "가격대", "예산", "정도", "내외", "최저가로", "최저가",
]
_FILLER = {
    "좋은", "괜찮은", "가성비", "저렴한", "싼", "제일", "가장", "최고의", "인기", "인기있는", "요즘", "쓸만한", "쓸",
    "제품", "상품", "물건", "거", "것", "걸", "걸로", "으로", "로", "용", "때", "필요한", "할", "쓰기", "입기", "좋을",
    "선물", "선물로", "선물용", "부모님", "엄마", "아빠", "어머니", "아버지", "여자친구", "남자친구", "친구", "아이", "아기",
    "내", "나", "제", "저", "우리", "에", "의", "을", "를", "이", "가", "은", "는", "도", "만", "더", "줘", "주는", "위한",
    "자취할", "가벼운", "튼튼한", "예쁜", "편한", "조용한", "오래", "쓰는", "하나", "한", "개", "살", "만한", "있는",
}
_TARGETS = {"부모님": "부모님", "엄마": "어머니", "어머니": "어머니", "아빠": "아버지", "아버지": "아버지", "여자친구": "여자친구",
            "남자친구": "남자친구", "아이": "아이", "아기": "아기", "할머니": "할머니", "할아버지": "할아버지", "친구": "친구"}
_PRIORITY_WORDS = {
    "가성비": "price", "저렴": "price", "싼": "price", "최저가": "price", "가벼운": "portability", "휴대": "portability",
    "튼튼": "reliability", "오래": "reliability", "편한": "comfort", "편안": "comfort", "예쁜": "design", "디자인": "design",
    "성능": "performance", "빠른 배송": "shipping", "무료배송": "shipping", "쉬운": "usability", "간편": "usability",
}
_PARTICLES = re.compile(r"(으로|에서|에게|한테|이랑|랑|로|을|를|은|는|이|가|의|에|도)$")


def _to_won(number: str, unit: str) -> int:
    value = float(number.replace(",", ""))
    unit = re.sub(r"\s", "", unit)
    mult = 1
    if unit.startswith("천만"):
        mult = 10_000_000
    elif unit.startswith("백만"):
        mult = 1_000_000
    elif unit.startswith("만"):
        mult = 10_000
    elif unit.startswith("천"):
        mult = 1_000
    return int(value * mult)


def parse_budget(text: str) -> tuple[int | None, int | None, str]:
    """(min, max, 예산 표현을 뺀 나머지 문장)"""
    m = _RANGE.search(text)
    if m:
        hi = _to_won(m.group(3), m.group(4))
        lo = _to_won(m.group(1), m.group(2) or m.group(4))
        if lo <= hi:
            return lo, hi, text[:m.start()] + " " + text[m.end():]
    m = _BUDGET.search(text)
    if not m:
        return None, None, text
    amount = _to_won(m.group(1), m.group(2))
    if amount < 1000:  # "3천", "5만" 같은 단위가 아닌 숫자는 예산으로 보지 않는다
        return None, None, text
    qualifier = m.group(3) or ""
    rest = text[:m.start()] + " " + text[m.end():]
    if qualifier == "대":
        digits = len(str(amount)) - 1
        step = 10 ** digits if str(amount)[1:].strip("0") == "" else 10 ** (len(str(amount)) - len(str(amount).rstrip("0")))
        return amount, amount + step - 1, rest
    if qualifier in ("이상", "부터", "넘는", "초과"):
        return amount, None, rest
    return None, amount, rest


def rule_based_intent(message: str, previous: Intent | None = None) -> Intent:
    text = message.strip()
    lo, hi, rest = parse_budget(text)
    lowered = rest

    sort = None
    if re.search(r"최저가|가장\s*싼|제일\s*싼|더\s*싼|더\s*저렴|낮은\s*가격", text):
        sort = "price_asc"
    elif re.search(r"가장\s*비싼|제일\s*비싼|고급|프리미엄", text):
        sort = "price_desc" if re.search(r"비싼", text) else None

    priorities = sorted({v for k, v in _PRIORITY_WORDS.items() if k in text})
    target = next((v for k, v in _TARGETS.items() if k in text), None)
    purpose = "선물" if "선물" in text else None
    if target and not purpose and re.search(r"(드릴|줄|주려고|사 드)", text):
        purpose = "선물"
    excludes = re.findall(r"([가-힣A-Za-z0-9]+)\s*(?:은|는)?\s*(?:빼고|제외)", text)

    for phrase in _STOP_PHRASES:
        lowered = lowered.replace(phrase, " ")
    lowered = re.sub(r"(빼고|제외하고|제외)", " ", lowered)
    tokens = []
    for token in re.split(r"[\s,.!?~]+", lowered):
        token = token.strip("\"'()[]")
        if not token or token in _FILLER or token in excludes:
            continue
        stripped = _PARTICLES.sub("", token) if len(token) > 2 else token
        if stripped and stripped not in _FILLER:
            tokens.append(stripped)
    keyword = " ".join(tokens[:6])

    intent = Intent(
        search_keyword=keyword, product_type=keyword or None, budget_min=lo, budget_max=hi, purpose=purpose,
        target_user=target, priorities=priorities, exclude_keywords=excludes, sort=sort,
    )
    if not keyword and previous and previous.search_keyword:
        # "더 싼 걸로", "10만 원 이하로" 같은 후속 요청 → 직전 상품 조건을 이어받는다
        merged = previous.model_copy(deep=True)
        merged.budget_min = lo if (lo is not None or hi is not None) else previous.budget_min
        merged.budget_max = hi if (lo is not None or hi is not None) else previous.budget_max
        merged.sort = sort or previous.sort
        merged.priorities = sorted(set(previous.priorities) | set(priorities))
        merged.exclude_keywords = sorted(set(previous.exclude_keywords) | set(excludes))
        merged.needs_clarification, merged.clarifying_question = False, None
        return merged
    if not keyword:
        intent.needs_clarification = True
        who = f"{target}께 " if target else ""
        intent.clarifying_question = f"{who}어떤 종류의 상품을 찾으세요? 예: 무선 이어폰, 안마기, 영양제"
    return intent


def describe_conditions(intent: Intent) -> list[str]:
    chips: list[str] = []
    if intent.search_keyword:
        chips.append(intent.search_keyword)
    if intent.budget_min and intent.budget_max:
        chips.append(f"{won(intent.budget_min)} ~ {won(intent.budget_max)}")
    elif intent.budget_max:
        chips.append(f"{won(intent.budget_max)} 이하")
    elif intent.budget_min:
        chips.append(f"{won(intent.budget_min)} 이상")
    if intent.purpose:
        chips.append(f"용도: {intent.purpose}")
    if intent.target_user:
        chips.append(f"대상: {intent.target_user}")
    chips += [f"브랜드: {b}" for b in intent.brands[:3]]
    chips += [f"제외: {k}" for k in intent.exclude_keywords[:3]]
    if intent.sort == "price_asc":
        chips.append("낮은 가격순")
    return chips


def won(amount) -> str:
    amount = int(amount)
    if amount >= 10000 and amount % 10000 == 0:
        return f"{amount // 10000:,}만 원"
    return f"{amount:,}원"
