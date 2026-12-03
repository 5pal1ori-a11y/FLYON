"""추천 설명 생성(Picko 엔진). 외부 AI 없이, 계산된 사실만으로 문장을 만든다.

쓸 수 있는 사실: 가격과 후보들 사이의 가격 위치, 예산 여유, 배송비, 판매처 수, 상품명에서 확인된 조건, 브랜드.
쓸 수 없는 것: 사용 후기, 성능 평가, 상품명에 없는 사양 — 데이터가 없으므로 말하지 않는다.
"""
from statistics import median

from .. import catalog
from ..errors import josa
from .intent import Intent, budget_phrase, won
from .scoring import Scored


def _price_facts(s: Scored, scored: list[Scored], intent: Intent) -> tuple[list[str], list[str]]:
    pros, cons = [], []
    prices = [float(x.price) for x in scored if x.price is not None]
    if s.price is None or len(prices) < 2:
        return pros, cons
    price = float(s.price)
    if price == min(prices) and prices.count(price) == 1:
        pros.append(f"후보 {len(prices)}개 중 가장 저렴해요")
    elif len(prices) >= 3:
        mid = median(prices)
        if mid and price <= mid * 0.9:
            pros.append(f"후보 가격의 중간값보다 {round((1 - price / mid) * 100)}% 저렴해요")
        elif mid and price >= mid * 1.25:
            cons.append(f"후보 가격의 중간값보다 {round((price / mid - 1) * 100)}% 비싸요")
    if intent.budget_max and price <= intent.budget_max:
        room = intent.budget_max - int(price)
        if room >= intent.budget_max * 0.1:
            pros.append(f"예산보다 {won(room)} 여유가 있어요")
    return pros, cons


def _best_for(s: Scored, scored: list[Scored], intent: Intent) -> str | None:
    prices = [float(x.price) for x in scored if x.price is not None]
    cheapest = s.price is not None and prices and float(s.price) == min(prices)
    who = f"{intent.target_user} " if intent.target_user else ""
    if intent.purpose == "선물":
        tail = "선물을 예산 안에서 고르려는 분" if intent.budget_max and not s.over_budget else "선물을 찾는 분"
        return f"{who}{tail}"
    if intent.purpose:
        return f"{intent.purpose} 용도로 쓰려는 분"
    if cheapest and len(prices) > 1:
        return "가격을 가장 중요하게 보는 분"
    if s.product.brand and intent.brands:
        return f"{s.product.brand.name} 제품을 찾는 분"
    return None


def describe(s: Scored, scored: list[Scored], intent: Intent) -> dict:
    """상품 하나의 추천 이유·장점·주의점."""
    best = catalog.best_offer(s.product)
    price_pros, price_cons = _price_facts(s, scored, intent)
    reasons = [r for r in s.reasons if not (r.startswith("예산 ") and any("여유가 있어요" in p for p in price_pros))]
    pros = list(dict.fromkeys([*[r for r in reasons if "조건에 맞아요" in r], *price_pros, *reasons]))
    cons = list(dict.fromkeys([*s.cautions, *price_cons]))
    if best is not None and best.shipping_fee is None:
        cons.append("배송비는 판매처에서 확인이 필요해요")
    elif best is not None and best.shipping_fee and s.price is not None:
        cons.append(f"배송비 {won(best.shipping_fee)}이 따로 붙어요")
    if pros:
        lead = pros[:2]
        reason = ". ".join(lead) + "."
    else:
        reason = "찾는 상품 종류와 관련된 상품이에요."
    return {"reason": reason, "pros": pros[:3], "cons": cons[:3], "best_for": _best_for(s, scored, intent), "analysis_source": "rules"}


def summarize(understanding: str, scored: list[Scored], items: dict[int, dict], intent: Intent) -> str:
    """전체 요약: 이해한 조건 → 몇 개를 찾았고 가격대가 어떤지 → 1순위와 그 이유 → 2순위와의 차이."""
    top = scored[0]
    parts = [understanding]
    prices = sorted(float(x.price) for x in scored if x.price is not None)
    if len(scored) == 1:
        parts.append("조건에 맞는 상품을 1개 찾았어요.")
    elif len(prices) >= 2 and prices[0] != prices[-1]:
        parts.append(f"조건에 맞는 상품 {len(scored)}개를 찾았고, 가격은 {won(prices[0])}부터 {won(prices[-1])}까지예요.")
    else:
        parts.append(f"조건에 맞는 상품 {len(scored)}개를 찾았어요.")
    price_text = f"({won(top.price)})" if top.price is not None else ""
    parts.append(f"가장 잘 맞는 상품은 '{top.product.canonical_name}'{price_text}이에요. {items[top.product.id]['reason']}")
    if len(scored) >= 2:
        second = scored[1]
        name = josa(f"'{second.product.canonical_name}'", "은", "는")
        if top.price is not None and second.price is not None and second.price != top.price:
            diff = won(int(abs(second.price - top.price)))
            extra = next((r for r in second.reasons if "조건에 맞아요" in r and r not in top.reasons), None)
            if second.price > top.price:
                parts.append(f"2순위 {name} {diff} 더 비싸요." + (f" 대신 {extra}." if extra else ""))
            else:
                parts.append(f"2순위 {name} {diff} 더 저렴하지만 조건에 맞는 정도가 조금 낮아요.")
    if intent.corrected_from:
        fixed = josa(f"'{intent.corrected_to or intent.search_keyword}'", "으로", "로")
        parts.insert(1, f"{josa(repr(intent.corrected_from), '은', '는')} {fixed} 이해했어요.")
    return " ".join(p for p in parts if p)


def followups(scored: list[Scored], intent: Intent) -> list[str]:
    """이어서 물어볼 만한 말."""
    top = scored[0]
    out: list[str] = []
    if intent.sort != "price_asc" and len(scored) > 1:
        out.append("더 저렴한 걸로 찾아줘")
    if intent.budget_max:
        out.append("더 좋은 걸로 보여줘")
    elif top.price is not None:
        rounded = int(top.price) // 10000 * 10000 or int(top.price)
        out.append(f"{won(rounded)} 이하로만 보여줘")
    brands = list(dict.fromkeys(s.product.brand.name for s in scored if s.product.brand))
    if not intent.brands and len(brands) >= 2:
        out.append(f"{brands[0]} 걸로만 보여줘")
    if top.product.brand and len(brands) >= 2 and top.product.brand.name not in intent.exclude_brands:
        out.append(f"{josa(top.product.brand.name, '은', '는')} 빼고 보여줘")
    return out[:4]


__all__ = ["describe", "summarize", "followups", "budget_phrase"]
