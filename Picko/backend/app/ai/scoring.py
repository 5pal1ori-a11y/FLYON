"""추천 점수. 코드로 계산하며(LLM 이 점수를 만들지 않는다) 제휴 수수료는 반영하지 않는다.

초기 가중치: 예산 30 · 사용 목적 30 · 제품 특성 20 · 리뷰 신뢰도 10 · 구매 조건 10
데이터가 없는 항목(예: 리뷰)은 점수에서 빼고 나머지 가중치를 다시 정규화한다.
"""
from collections import Counter
from dataclasses import dataclass, field
from decimal import Decimal

from .. import catalog
from ..catalog import norm
from ..models import Product
from . import knowledge
from .intent import Intent, won

WEIGHTS = {"budget": 30, "purpose": 30, "attributes": 20, "reviews": 10, "purchase": 10}
RENTAL_WORDS = ["렌탈", "대여", "약정", "월 납부", "월납"]
ACCESSORY_WORDS = ["케이스", "커버", "필름", "이어팁", "이어캡", "스트랩", "거치대", "파우치", "충전기", "케이블", "부품",
                   "호환", "리필", "필터", "키링", "스티커", "보호", "액세서리", "악세사리", "더스트백", "교체용"]


@dataclass
class Scored:
    product: Product
    score: float = 0.0
    breakdown: dict[str, float | None] = field(default_factory=dict)
    reasons: list[str] = field(default_factory=list)
    cautions: list[str] = field(default_factory=list)
    over_budget: bool = False
    price: Decimal | None = None


def _relevance(title: str, intent: Intent, majority_category: str | None, product: Product) -> tuple[float, list[str], list[str]]:
    reasons, cautions = [], []
    title_n = norm(title)
    tokens = [t for t in intent.search_keyword.split() if t]
    hits = sum(1 for t in tokens if norm(t) and norm(t) in title_n)
    score = hits / len(tokens) if tokens else 0.5
    ptype = knowledge.type_for_keyword(intent.product_type or "") or knowledge.type_for_keyword(intent.search_keyword)
    if ptype is not None and score < 0.75:
        # 표기가 달라도 같은 종류면 관련 상품으로 본다(예: '무선 이어폰' ↔ '블루투스 이어버드')
        names = [ptype.keyword, *ptype.aliases, *ptype.related]
        if any(knowledge.squash(n) and knowledge.squash(n) in knowledge.squash(title) for n in names):
            score = 0.75
    if tokens and hits == len(tokens):
        reasons.append("찾는 상품 종류와 상품명이 일치해요")
    must = [k for k in intent.must_keywords if norm(k)]
    if must:
        ok = sum(1 for k in must if norm(k) in title_n)
        score = score * 0.5 + 0.5 * ok / len(must)
    query_n = norm(intent.search_keyword + " ".join(intent.must_keywords))
    if any(w in title for w in ACCESSORY_WORDS if norm(w) not in query_n):
        score *= 0.3
        cautions.append("본품이 아닌 액세서리·소모품일 수 있어요")
    if any(w in title for w in RENTAL_WORDS if w not in intent.search_keyword):
        score *= 0.3  # 표시 가격이 판매가가 아니라 월 요금일 수 있다
        cautions.append("구매가 아니라 렌탈·약정 상품일 수 있어요")
    if any(norm(k) and norm(k) in title_n for k in intent.exclude_keywords):
        score = 0.0
    top = (product.source_category or "").split(" > ")[0]
    if majority_category and top and top != majority_category:
        score *= 0.7
    return min(score, 1.0), reasons, cautions


def score_products(products: list[Product], intent: Intent, preferred_brands: list[str] | None = None,
                   excluded_brands: list[str] | None = None) -> list[Scored]:
    def expand(brands: list[str]) -> set[str]:
        return {norm(name) for b in brands for name in knowledge.brand_names(b) if norm(name)}

    preferred = expand((preferred_brands or []) + intent.brands)
    excluded = expand((excluded_brands or []) + intent.exclude_brands)
    # 사용자가 말한 조건("조용한", "자취방") → 상품명에서 찾아볼 단어 묶음
    wanted: list[tuple[str, tuple[str, ...]]] = []
    for key in intent.wants:
        if key in knowledge.PREFERENCES and knowledge.PREFERENCES[key][2]:
            wanted.append((knowledge.PREFERENCES[key][1], knowledge.PREFERENCES[key][2]))
        elif key in knowledge.SITUATIONS and knowledge.SITUATIONS[key][1]:
            wanted.append((f"{knowledge.SITUATIONS[key][0]}에 맞는", knowledge.SITUATIONS[key][1]))
    wanted = list(dict(wanted).items())
    tops = Counter((p.source_category or "").split(" > ")[0] for p in products if p.source_category)
    majority = tops.most_common(1)[0][0] if tops else None

    results: list[Scored] = []
    for product in products:
        best = catalog.best_offer(product)
        price = catalog.effective_price(best) if best else None
        item = Scored(product=product, price=price)
        brand_n = norm(product.brand.name) if product.brand else ""
        title_flat = knowledge.squash(product.canonical_name)
        if (brand_n and brand_n in excluded) or any(knowledge.squash(b) and knowledge.squash(b) in title_flat for b in excluded):
            continue

        # 1) 예산 적합도
        budget: float | None = None
        if intent.budget_max or intent.budget_min:
            if price is None:
                budget = 0.2
                item.cautions.append("가격을 확인하지 못했어요")
            elif intent.budget_max and price > intent.budget_max:
                over = float(price) / intent.budget_max - 1
                if over > 0.3:  # 예산을 크게 넘는 상품은 후보에서 뺀다
                    continue
                budget = 0.4 if over <= 0.1 else 0.0
                item.over_budget = True
                item.cautions.append(f"예산({won(intent.budget_max)})을 {won(int(price) - intent.budget_max)} 넘어요")
            elif intent.budget_min and price < intent.budget_min:
                budget = 0.5
            else:
                budget = 1.0
                if intent.budget_max:
                    item.reasons.append(f"예산 {won(intent.budget_max)} 이내예요")

        # 2) 사용 목적 적합도(검색 조건과의 관련성)
        purpose, r, c = _relevance(product.canonical_name, intent, majority, product)
        item.reasons += r
        item.cautions += c

        # 3) 제품 특성(확인 가능한 정보의 충실도 + 선호 브랜드)
        attributes = 0.4 + (0.2 if brand_n else 0) + (0.2 if product.model_number else 0)
        if preferred and ((brand_n and brand_n in preferred) or any(knowledge.squash(b) in title_flat for b in preferred)):
            attributes += 0.2
            item.reasons.append(f"원하는 브랜드({product.brand.name if product.brand else '상품명 기준'})예요")
        if wanted:
            # 조건을 말했으면 '확인된 조건의 비율'이 특성 점수의 절반을 차지한다. 상품명에 없으면 확인 못 했다고 적는다.
            matched = 0
            for label, words in wanted:
                found = next((w for w in words if knowledge.squash(w) in title_flat), None)
                if found:
                    matched += 1
                    item.reasons.append(f"'{found}' 표시가 있어 {label} 조건에 맞아요")
                else:
                    item.cautions.append(f"{label} 조건은 상품명에서 확인하지 못했어요")
            attributes = min(1.0, attributes * 0.5 + 0.5 * matched / len(wanted))

        # 4) 리뷰 신뢰도 — 현재 연결된 공급처는 리뷰 데이터를 제공하지 않는다
        reviews: float | None = None

        # 5) 구매 조건
        purchase = 0.5
        if best is not None:
            if best.shipping_fee is not None and best.shipping_fee == 0:
                purchase = 0.9
                item.reasons.append("무료배송이에요")
            elif best.shipping_fee is not None:
                purchase = 0.4
            if best.availability_status == "out_of_stock":
                purchase = 0.0
                item.cautions.append("품절 상태예요")
        if len(product.offers) > 1:
            purchase = min(1.0, purchase + 0.1)
            item.reasons.append(f"판매처 {len(product.offers)}곳의 가격을 비교할 수 있어요")

        item.breakdown = {"budget": budget, "purpose": purpose, "attributes": attributes, "reviews": reviews, "purchase": purchase}
        used = {k: v for k, v in item.breakdown.items() if v is not None}
        total_weight = sum(WEIGHTS[k] for k in used)
        item.score = round(sum(WEIGHTS[k] * v for k, v in used.items()) / total_weight * 100, 1) if total_weight else 0.0
        results.append(item)

    def sort_key(s: Scored):
        price_rank = float(s.price) if s.price is not None else float("inf")
        if intent.sort == "price_asc":
            return (s.breakdown.get("purpose", 0) < 0.5, price_rank)
        if intent.sort == "price_desc":
            return (s.breakdown.get("purpose", 0) < 0.5, -price_rank if s.price is not None else float("inf"))
        return (-s.score, price_rank if "price" in intent.priorities else 0)

    results.sort(key=sort_key)
    relevant = [s for s in results if (s.breakdown.get("purpose") or 0) >= 0.5]
    if relevant:  # 관련성이 낮은 항목(액세서리 등)은 본품 후보가 있을 때 추천하지 않는다
        results = relevant
    in_budget = [s for s in results if not s.over_budget]
    if len(in_budget) >= 3:  # 예산 안의 후보가 충분하면 초과 상품은 추천에서 뺀다
        results = in_budget
    return results
