"""구매 의도(Intent) 스키마와 Picko 엔진의 한국어 의도 분석기.

외부 AI API 를 쓰지 않는다. 예산 표현 문법 + 지식 사전(knowledge.py: 상품 유형·별칭·오타, 브랜드, 조건·상황 표현)으로
문장을 검색 조건으로 바꾼다. 사전에 없는 말은 일반 규칙(조사·군말 제거)으로 처리한다.
"""
import re

from pydantic import BaseModel, Field

from . import knowledge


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
    wants: list[str] = Field(default_factory=list, description="조건·상황 표현(knowledge.PREFERENCES / SITUATIONS 의 키). 상품명에서 확인할 단서")
    corrected_from: str | None = Field(default=None, description="오타를 고쳐 이해한 경우 사용자가 쓴 원래 표현")
    corrected_to: str | None = Field(default=None, description="고쳐서 이해한 표현")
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
    "자취할", "되는", "달린", "가벼운", "튼튼한", "예쁜", "편한", "조용한", "오래", "쓰는", "하나", "한", "개", "살", "만한", "있는",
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


_ADJECTIVE_KEYS = {"조용", "소음", "가벼", "작은", "큰", "튼튼", "오래", "저전력", "전기세", "세척", "간편", "쉬운", "예쁜", "고급", "가성비", "저렴", "무료배송"}
_SITUATION_TAIL = {"놓을", "둘", "쓸", "쓰려고", "쓰는", "할", "때", "하는", "갈", "가는", "다닐", "다니는", "들고", "넣을", "줄", "드릴", "쓰기", "좋은"}
_TARGET_TAILS = {"", "께", "한테", "에게", "이랑", "랑", "가", "이", "는", "은", "의", "를", "을", "용", "도", "님", "께서", "선물", "선물로", "선물용"}
_SHORTHAND = {"노캔": "노이즈캔슬링", "블투": "블루투스"}
_UPGRADE = re.compile(r"더\s*(좋은|비싼|고급|상위|괜찮은)|한\s*단계\s*위|상위\s*모델")


def _loose_pattern(flat: str) -> re.Pattern:
    """공백 없이 정규화된 표현을 원문에서 찾는 패턴(글자 사이 공백 허용)."""
    return re.compile(r"\s*".join(re.escape(ch) for ch in flat), re.I)


def _is_brand_token(token: str, brands: list[str]) -> bool:
    lowered = token.lower()
    return any(lowered == name.lower() for brand in brands for name in knowledge.brand_names(brand))


def rule_based_intent(message: str, previous: Intent | None = None) -> Intent:
    text = message.strip()
    lo, hi, rest = parse_budget(text)

    sort = None
    if re.search(r"최저가|가장\s*싼|제일\s*싼|더\s*싼|더\s*저렴|낮은\s*가격", text):
        sort = "price_asc"
    elif re.search(r"가장\s*비싼|제일\s*비싼", text):
        sort = "price_desc"

    # ── 지식 사전으로 읽는 부분: 대상, 상황, 조건, 브랜드, 상품 유형 ──
    words = re.split(r"[\s,.!?~]+", text)
    target_key = next((k for k in sorted(knowledge.TARGETS, key=len, reverse=True)
                       if any(w.startswith(k) and w[len(k):] in _TARGET_TAILS for w in words)), None)
    target = knowledge.TARGETS[target_key] if target_key else None
    situation_key = next((k for k in sorted(knowledge.SITUATIONS, key=len, reverse=True) if k in text), None)
    wants = [k for k in knowledge.PREFERENCES if k in text]
    if situation_key:
        wants.append(situation_key)
    priorities = sorted({v for k, v in _PRIORITY_WORDS.items() if k in text}
                        | {knowledge.PREFERENCES[k][0] for k in wants if k in knowledge.PREFERENCES and knowledge.PREFERENCES[k][0]})
    purpose = "선물" if "선물" in text else (knowledge.SITUATIONS[situation_key][0] if situation_key else None)
    if target and not purpose and re.search(r"(드릴|줄|주려고|사 드)", text):
        purpose = "선물"

    excludes = re.findall(r"([가-힣A-Za-z0-9]+?)\s*(?:은|는)?\s*(?:빼고|제외|말고)", text)
    brands = knowledge.find_brands(text)
    exclude_brands = [b for b in brands if any(_is_brand_token(e, [b]) for e in excludes)]
    brands = [b for b in brands if b not in exclude_brands]
    exclude_keywords = [e for e in excludes if not any(_is_brand_token(e, [b]) for b in exclude_brands)]

    match = knowledge.find_product_type(rest)
    corrected_from = corrected_to = None
    working = rest
    if match is not None:
        if match.corrected:
            corrected_from, corrected_to = match.matched, match.replacement
            working = working.replace(match.matched, match.replacement)
        elif match.matched in knowledge.SLANG:
            working = _loose_pattern(match.matched).sub(f" {match.type.keyword} ", working, count=1)

    for phrase in _STOP_PHRASES:
        working = working.replace(phrase, " ")
    working = re.sub(r"(빼고|제외하고|제외|말고)", " ", working)
    tokens: list[str] = []
    for token in re.split(r"[\s,.!?~]+", working):
        token = token.strip("\"'()[]")
        if not token or token in _FILLER or token in excludes or token in _SITUATION_TAIL:
            continue
        if any(token.startswith(k) for k in wants if k in _ADJECTIVE_KEYS):
            continue  # "조용한", "가벼운" 같은 조건 표현은 검색어가 아니라 조건으로 쓴다
        keep_exact = situation_key in knowledge.SITUATIONS.get(situation_key or "", ("", ()))[1]  # "게이밍", "캠핑"은 검색어로도 쓴다
        if situation_key and token.startswith(situation_key) and token != situation_key + "용" and not (keep_exact and token == situation_key):
            continue  # "자취방에", "운동할"
        if target_key and token.startswith(target_key) and token[len(target_key):] in _TARGET_TAILS:
            continue
        stripped = _PARTICLES.sub("", token) if len(token) > 2 else token
        stripped = _SHORTHAND.get(stripped, stripped)
        if stripped and stripped not in _FILLER and stripped not in excludes:
            tokens.append(stripped)
    if previous and previous.search_keyword and tokens and all(_is_brand_token(t, brands + exclude_brands) for t in tokens):
        tokens = []  # "삼성 걸로" 같은 후속 요청: 브랜드만 바꾼다
    keyword = " ".join(tokens[:6])
    type_name = match.type.keyword if match else ""
    wants = [k for k in wants if k not in type_name and k != "게이밍"]  # 상품 종류 이름에 든 말("무선")은 조건으로 다시 세지 않는다
    if not keyword and match is None and not (lo or hi or target or purpose or brands) and knowledge.is_smalltalk(text):
        return Intent(is_shopping_request=False)

    intent = Intent(
        search_keyword=keyword, product_type=match.type.keyword if match else (keyword or None),
        category=match.type.category if match else None, budget_min=lo, budget_max=hi, purpose=purpose,
        target_user=target, priorities=priorities, brands=brands, exclude_brands=exclude_brands,
        exclude_keywords=exclude_keywords, wants=wants, corrected_from=corrected_from, corrected_to=corrected_to, sort=sort,
    )
    if not keyword and previous and previous.search_keyword:
        # "더 싼 걸로", "10만 원 이하로", "삼성 걸로", "조용한 걸로" 같은 후속 요청 → 직전 상품 조건을 이어받는다
        merged = previous.model_copy(deep=True)
        explicit_budget = lo is not None or hi is not None
        merged.budget_min = lo if explicit_budget else previous.budget_min
        merged.budget_max = hi if explicit_budget else previous.budget_max
        if not explicit_budget and _UPGRADE.search(text):
            # "더 좋은 걸로": 직전 예산 상한 근처부터 그 위 가격대를 본다
            if previous.budget_max:
                merged.budget_min, merged.budget_max = int(previous.budget_max * 0.7), int(previous.budget_max * 1.5)
            merged.sort = None
            priorities = sorted(set(priorities) | {"performance"})
        else:
            merged.sort = sort or previous.sort
        merged.priorities = sorted(set(previous.priorities) | set(priorities))
        merged.exclude_keywords = sorted(set(previous.exclude_keywords) | set(exclude_keywords))
        merged.exclude_brands = sorted(set(previous.exclude_brands) | set(exclude_brands))
        merged.brands = brands or [b for b in previous.brands if b not in exclude_brands]
        merged.wants = list(dict.fromkeys([*previous.wants, *wants]))
        merged.corrected_from = merged.corrected_to = None
        merged.needs_clarification, merged.clarifying_question = False, None
        return merged
    if match is None and not (lo or hi or target or purpose or brands) and knowledge.is_smalltalk(text):
        return Intent(is_shopping_request=False)  # "오늘 날씨 어때?" 같은 잡담은 상품 검색으로 넘기지 않는다
    if not keyword:
        intent.needs_clarification = True
        who = f"{target}께 드릴 " if target and purpose == "선물" else ""
        intent.clarifying_question = f"{who}어떤 종류의 상품을 찾으세요? 아래에서 고르거나 직접 말씀해 주세요."
    return intent


def clarify_suggestions(intent: Intent) -> list[str]:
    """되물을 때 함께 보여 줄 선택지. 상품이 아니라 '찾아볼 상품 종류'다."""
    prefix = budget_phrase(intent)
    prefix = f"{prefix} " if prefix else ""
    situation = next((knowledge.SITUATIONS[k][0] for k in intent.wants
                      if k in knowledge.SITUATIONS and knowledge.SITUATIONS[k][0] in knowledge.GIFT_IDEAS), None)
    who = f"{intent.target_user} 선물 " if intent.target_user else ""
    return [f"{who}{prefix}{idea}".strip() for idea in knowledge.gift_ideas(intent.target_user, situation)[:4]]


def describe_conditions(intent: Intent) -> list[str]:
    chips: list[str] = []
    if intent.search_keyword:
        chips.append(intent.search_keyword)
    if budget_phrase(intent):
        chips.append(budget_phrase(intent))
    if intent.purpose:
        chips.append(f"용도: {intent.purpose}")
    if intent.target_user:
        chips.append(f"대상: {intent.target_user}")
    chips += [f"브랜드: {b}" for b in intent.brands[:3]]
    labels = [knowledge.PREFERENCES[k][1] for k in intent.wants if k in knowledge.PREFERENCES and knowledge.PREFERENCES[k][2]]
    chips += [label for label in dict.fromkeys(labels) if label not in intent.search_keyword][:3]
    chips += [f"제외: {k}" for k in [*intent.exclude_brands, *intent.exclude_keywords][:3]]
    if intent.sort == "price_asc":
        chips.append("낮은 가격순")
    return chips


def budget_phrase(intent: Intent) -> str:
    """예산을 사람이 말하듯 적는다: '15만 원 이하', '3만 원대', '5만 원~10만 원'."""
    lo, hi = intent.budget_min, intent.budget_max
    if lo and hi:
        span = hi + 1 - lo
        if span > 0 and lo % span == 0 and str(span).strip("0") == "1":  # 3만 원대(30,000~39,999), 20만 원대
            return f"{won(lo)}대"
        return f"{won(lo)}~{won(hi)}"
    if hi:
        return f"{won(hi)} 이하"
    if lo:
        return f"{won(lo)} 이상"
    return ""


def won(amount) -> str:
    amount = int(amount)
    if amount >= 10000 and amount % 10000 == 0:
        return f"{amount // 10000:,}만 원"
    return f"{amount:,}원"
