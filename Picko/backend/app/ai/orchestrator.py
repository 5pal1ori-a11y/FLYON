"""Shopping Orchestrator.

요청 → 의도 분석 → (필요 시 되묻기) → 공급처 검색 → 정규화·중복 제거 → 점수 → 응답 생성.
상품·가격은 항상 공급처 검색 결과에서만 가져온다. LLM 이 없거나 실패하면 규칙 기반으로 끝까지 동작한다.
"""
import time

from sqlalchemy.ext.asyncio import AsyncSession

from .. import catalog, search_service
from ..errors import josa
from ..models import UserPreference
from ..providers.base import DataPolicy, SearchQuery
from ..schemas import product_out
from . import llm as llm_module
from .intent import Intent, describe_conditions, rule_based_intent, won
from .scoring import Scored, score_products

MAX_RETURNED = 8
REVIEW_NOTICE = "연결된 공급처가 리뷰 데이터를 제공하지 않아 리뷰는 추천 점수에 반영하지 않았어요."


def _understanding(intent: Intent) -> str:
    parts = []
    if intent.target_user:
        parts.append(f"{intent.target_user}")
    if intent.purpose:
        parts.append(f"{intent.purpose}용")
    head = " ".join(parts)
    budget = ""
    if intent.budget_min and intent.budget_max:
        budget = f"{won(intent.budget_min)}~{won(intent.budget_max)} "
    elif intent.budget_max:
        budget = f"{won(intent.budget_max)} 이하 "
    elif intent.budget_min:
        budget = f"{won(intent.budget_min)} 이상 "
    text = f"{budget}{intent.search_keyword}".strip()
    return f"{head + ' ' if head else ''}{josa(text, '을', '를')} 찾는 것으로 이해했어요."


def _template_item(s: Scored) -> dict:
    best = catalog.best_offer(s.product)
    pros = list(dict.fromkeys(s.reasons))[:3]
    cons = list(dict.fromkeys(s.cautions))
    if best is not None and best.shipping_fee is None:
        cons.append("배송비는 판매처에서 확인이 필요해요")
    reason = pros[0] if pros else "검색 조건과 관련된 상품이에요"
    return {"reason": reason, "pros": pros, "cons": cons[:3], "best_for": None, "analysis_source": "rules"}


async def run(
    db: AsyncSession, message: str, *, previous: Intent | None = None, history: list[dict] | None = None,
    preferences: UserPreference | None = None, forced_intent: Intent | None = None, extra_notices: list[str] | None = None,
) -> dict:
    started = time.monotonic()
    notices: list[str] = list(extra_notices or [])
    llm = llm_module.get_llm()
    mode = "rules"
    intent = forced_intent
    if intent is None and llm is not None:
        intent = await llm.parse_intent(message, previous, history or [])
        if intent is not None:
            mode = "llm"
            intent.search_keyword = intent.search_keyword.strip()[:80]
            if not intent.search_keyword and intent.is_shopping_request and not intent.needs_clarification:
                intent = None
    if intent is None:
        intent = rule_based_intent(message, previous)
        if llm is not None:
            notices.append("AI 분석에 일시적인 문제가 있어 기본 분석으로 검색했어요.")

    base = {
        "mode": mode, "intent": intent.model_dump(), "conditions": describe_conditions(intent), "understanding": None,
        "clarifying_question": None, "products": [], "providers": [], "data_status": "ok", "notices": notices,
        "suggestions": [], "summary_source": "rules",
    }

    if not intent.is_shopping_request:
        base["message"] = "저는 상품을 찾고 비교하는 일을 도와드려요. 찾고 싶은 상품을 말씀해 주세요."
        base["suggestions"] = ["10만 원 이하 무선 이어폰 추천해 줘", "가성비 좋은 로봇청소기 비교해 줘"]
        return base
    if intent.needs_clarification or not intent.search_keyword:
        question = intent.clarifying_question or "어떤 종류의 상품을 찾으세요?"
        base.update(message=question, clarifying_question=question)
        return base

    base["understanding"] = _understanding(intent)
    query = SearchQuery(
        keyword=" ".join([*intent.brands[:1], intent.search_keyword]).strip(), limit=30,
        sort=intent.sort or "relevance", price_min=intent.budget_min, price_max=None,
    )
    result = await search_service.search(db, query)
    base["providers"] = [p.model_dump() for p in result.providers]
    base["data_status"] = result.data_status
    if result.notice:
        notices.append(result.notice)
    if result.data_status in ("no_provider", "all_failed"):
        base["message"] = result.notice
        return base

    personalize = preferences is not None and preferences.personalization_enabled
    scored = score_products(
        result.products, intent,
        preferred_brands=list(preferences.preferred_brands) if personalize else None,
        excluded_brands=list(preferences.excluded_brands) if personalize else None,
    )
    scored = [s for s in scored if (s.breakdown.get("purpose") or 0) > 0][:MAX_RETURNED]
    if not scored:
        base["message"] = f"'{intent.search_keyword}' 조건에 맞는 상품을 찾지 못했어요. 검색어를 바꾸거나 예산을 넓혀 보세요."
        base["suggestions"] = [f"{intent.search_keyword} 예산 없이 다시 찾아줘"] if intent.budget_max else []
        return base

    items = {s.product.id: _template_item(s) for s in scored}
    notices.append(REVIEW_NOTICE)
    if any(s.over_budget for s in scored):
        notices.append("예산 안에서 찾은 상품이 적어 예산을 조금 넘는 상품도 함께 보여드려요.")
    if len(scored) < 3:
        notices.append(f"조건에 맞는 상품이 {len(scored)}개뿐이에요. 검색 결과가 충분하지 않을 수 있어요.")

    summary = None
    if llm is not None and mode == "llm":
        allowed = []
        for s in scored:
            best = catalog.best_offer(s.product)
            if best is None or not DataPolicy.from_dict(best.provider.data_policy).ai_analysis:
                continue
            allowed.append({
                "product_id": s.product.id, "rank": scored.index(s) + 1, "name": s.product.canonical_name,
                "brand": s.product.brand.name if s.product.brand else None, "price": int(s.price) if s.price is not None else None,
                "seller": best.seller_name, "shipping_fee": int(best.shipping_fee) if best.shipping_fee is not None else None,
                "category": s.product.source_category, "score": s.score, "over_budget": s.over_budget,
            })
        if allowed:
            analysis = await llm.analyze(intent, allowed)
            if analysis is not None:
                valid_ids = {a["product_id"] for a in allowed}
                for a in analysis.items:
                    if a.product_id in valid_ids:  # 목록에 없는 상품 ID 는 버린다(환각 방지)
                        items[a.product_id] = {"reason": a.reason, "pros": a.pros[:3], "cons": a.cons[:3], "best_for": a.best_for, "analysis_source": "llm"}
                summary = analysis.summary
                base["summary_source"] = "llm"
        elif scored:
            notices.append("공급처 약관상 AI 분석 허용 여부가 확인되지 않아, 상품 설명은 확인된 데이터만으로 작성했어요.")

    top = scored[0]
    if summary is None:
        price_text = f" 현재 확인된 가격은 {won(top.price)}이에요." if top.price is not None else ""
        summary = f"{base['understanding']} 조건에 맞는 상품 {len(scored)}개를 찾았어요. 가장 잘 맞는 상품은 '{top.product.canonical_name}'이에요.{price_text}"
    base["message"] = summary
    base["products"] = [
        {
            "product": product_out(s.product).model_dump(mode="json"), "score": s.score, "breakdown": s.breakdown,
            "over_budget": s.over_budget, **items[s.product.id],
        }
        for s in scored
    ]
    suggestions = []
    if intent.sort != "price_asc":
        suggestions.append("더 저렴한 걸로 찾아줘")
    if not intent.budget_max and top.price is not None:
        suggestions.append(f"{won(int(top.price) // 10000 * 10000 or int(top.price))} 이하로만 보여줘")
    base["suggestions"] = suggestions
    base["latency_ms"] = int((time.monotonic() - started) * 1000)
    return base
