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
from .intent import Intent, won

WEIGHTS = {"budget": 30, "purpose": 30, "attributes": 20, "reviews": 10, "purchase": 10}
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
    if tokens and hits == len(tokens):
        reasons.append("검색 조건과 상품명이 일치해요")
    must = [k for k in intent.must_keywords if norm(k)]
    if must:
        ok = sum(1 for k in must if norm(k) in title_n)
        score = score * 0.5 + 0.5 * ok / len(must)
    query_n = norm(intent.search_keyword + " ".join(intent.must_keywords))
    if any(w in title for w in ACCESSORY_WORDS if norm(w) not in query_n):
        score *= 0.3
        cautions.append("본품이 아닌 액세서리·소모품일 수 있어요")
    if any(norm(k) and norm(k) in title_n for k in intent.exclude_keywords):
        score = 0.0
    top = (product.source_category or "").split(" > ")[0]
    if majority_category and top and top != majority_category:
        score *= 0.7
    return min(score, 1.0), reasons, cautions


def score_products(products: list[Product], intent: Intent, preferred_brands: list[str] | None = None,
                   excluded_brands: list[str] | None = None) -> list[Scored]:
    preferred = {norm(b) for b in (preferred_brands or []) + intent.brands if norm(b)}
    excluded = {norm(b) for b in (excluded_brands or []) + intent.exclude_brands if norm(b)}
    tops = Counter((p.source_category or "").split(" > ")[0] for p in products if p.source_category)
    majority = tops.most_common(1)[0][0] if tops else None

    results: list[Scored] = []
    for product in products:
        best = catalog.best_offer(product)
        price = catalog.effective_price(best) if best else None
        item = Scored(product=product, price=price)
        brand_n = norm(product.brand.name) if product.brand else ""
        if brand_n and brand_n in excluded:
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
        if brand_n and brand_n in preferred:
            attributes += 0.2
            item.reasons.append(f"선호 브랜드({product.brand.name})예요")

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
