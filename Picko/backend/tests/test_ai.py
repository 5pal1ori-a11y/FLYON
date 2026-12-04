"""AI 에이전트 평가: Picko 엔진의 이해력(오타·줄임말·조건·후속 질문), 예산 준수, 환각 방지, 되묻기, 장애 대체, 한도."""
import pathlib

from sqlalchemy import select

from app.ai import knowledge
from app.ai import llm as llm_module
from app.ai.intent import Intent, clarify_suggestions, describe_conditions, parse_budget, rule_based_intent
from app.ai.llm import Analysis, ImageGuess, ItemAnalysis, LLMProvider
from app.models import Provider, Search, SystemSetting
from tests.conftest import signup

API = "/api/v1"


class FakeLLM(LLMProvider):
    name = "fake"

    def __init__(self, intent=None, analysis=None, image=None, fail=False):
        self.intent, self.analysis, self.image, self.fail = intent, analysis, image, fail
        self.analyze_calls: list[list[dict]] = []
        self.intent_calls: list[tuple] = []

    async def parse_intent(self, message, previous, history):
        self.intent_calls.append((message, previous, history))
        return None if self.fail else self.intent

    async def describe_image(self, image, media_type, hint):
        return None if self.fail else self.image

    async def analyze(self, intent, products):
        self.analyze_calls.append(products)
        return None if self.fail else (self.analysis(products) if callable(self.analysis) else self.analysis)


# ── 규칙 기반 의도 분석 ────────────────────────────────────────────────
def test_budget_parsing():
    assert parse_budget("15만 원 이하 이어폰")[:2] == (None, 150000)
    assert parse_budget("20만원대 노트북")[:2] == (200000, 299999)
    assert parse_budget("5만원대 선물")[:2] == (50000, 59999)
    assert parse_budget("5~10만원 사이 운동화")[:2] == (50000, 100000)
    assert parse_budget("30만 원 이상 청소기")[:2] == (300000, None)
    assert parse_budget("3천원 이하 볼펜")[:2] == (None, 3000)
    assert parse_budget("1,200,000원 이하 노트북")[:2] == (None, 1200000)
    assert parse_budget("갤럭시 버즈3 프로")[:2] == (None, None)


def test_rule_based_intent_examples():
    i = rule_based_intent("부모님 선물로 15만 원 이하의 좋은 무선 이어폰 찾아줘.")
    assert (i.search_keyword, i.budget_max, i.purpose, i.target_user) == ("무선 이어폰", 150000, "선물", "부모님")
    assert rule_based_intent("가성비 좋은 로봇청소기 비교해 줘.").search_keyword == "로봇청소기"
    vague = rule_based_intent("부모님 선물로 좋은 제품 찾아줘.")
    assert vague.needs_clarification and vague.clarifying_question
    excl = rule_based_intent("20만원대 노트북 케이스 빼고")
    assert excl.search_keyword == "노트북" and excl.exclude_keywords == ["케이스"]
    follow = rule_based_intent("더 싼 걸로 찾아줘", rule_based_intent("10만 원 이하 무선 이어폰 추천해 줘"))
    assert follow.search_keyword == "무선 이어폰" and follow.budget_max == 100000 and follow.sort == "price_asc"


def test_engine_understands_typos_slang_and_wording():
    typo = rule_based_intent("무선 이어펀 10만원 이하")
    assert (typo.search_keyword, typo.corrected_from, typo.corrected_to, typo.budget_max) == ("무선 이어폰", "이어펀", "이어폰", 100000)
    assert rule_based_intent("로청 추천해줘").search_keyword == "로봇청소기"
    slang = rule_based_intent("운동할 때 쓸 블투 이어폰")
    assert (slang.search_keyword, slang.category, slang.purpose) == ("무선 이어폰", "digital", "운동")
    assert rule_based_intent("게이밍 마우스 추천").search_keyword == "게이밍 마우스"  # 사용자가 쓴 수식어는 검색어에 남긴다
    assert rule_based_intent("갤럭시 버즈3 프로").brands == ["삼성"]
    # 사전에 없는 상품도 일반 규칙으로 검색어를 만든다
    assert rule_based_intent("여행용 캐리어 20만원 이하").search_keyword == "여행용 캐리어"
    assert knowledge.find_product_type("아이스 아메리카노 텀블러").type.keyword == "텀블러"


def test_engine_reads_conditions_people_and_exclusions():
    quiet = rule_based_intent("자취방에 놓을 조용한 공기청정기")
    assert quiet.search_keyword == "공기청정기" and set(quiet.wants) == {"조용", "자취"} and "조용한" in describe_conditions(quiet)
    assert rule_based_intent("삼성 말고 무선 이어폰").exclude_brands == ["삼성"]
    phone = rule_based_intent("아이폰 케이스")  # '아이'를 받는 사람으로 오해하지 않는다
    assert phone.target_user is None and phone.search_keyword == "아이폰 케이스" and phone.brands == ["애플"]
    assert rule_based_intent("아이 선물 장난감").target_user == "아이"
    assert rule_based_intent("3만 원대 집들이 선물").needs_clarification
    assert describe_conditions(rule_based_intent("20만원대 노트북"))[1] == "20만 원대"


def test_engine_followups_keep_context():
    first = rule_based_intent("10만 원 이하 무선 이어폰 추천해 줘")
    brand = rule_based_intent("삼성 걸로", first)
    assert (brand.search_keyword, brand.brands, brand.budget_max) == ("무선 이어폰", ["삼성"], 100000)
    better = rule_based_intent("더 좋은 걸로 보여줘", first)
    assert better.search_keyword == "무선 이어폰" and better.budget_max == 150000 and better.budget_min == 70000
    assert rule_based_intent("소니는 빼고", first).exclude_brands == ["소니"]
    assert rule_based_intent("20만원까지", first).budget_max == 200000
    assert rule_based_intent("로봇청소기 보여줘", first).search_keyword == "로봇청소기"  # 새 상품을 말하면 새로 시작


def test_rental_listing_is_not_treated_as_a_purchase():
    from app.ai import scoring
    from app.models import Product

    intent = rule_based_intent("20만원 이하 공기청정기")
    rental = Product(canonical_name="[단하루] 공기청정기 렌탈 월 12,900원")
    real = Product(canonical_name="퓨어 공기청정기 AP-100")
    score, _, cautions = scoring._relevance(rental.canonical_name, intent, None, rental)
    assert score < scoring._relevance(real.canonical_name, intent, None, real)[0] and any("렌탈" in c for c in cautions)


def test_engine_smalltalk_and_gift_choices():
    assert not rule_based_intent("오늘 날씨 어때?").is_shopping_request
    assert not rule_based_intent("안녕").is_shopping_request
    gift = rule_based_intent("부모님 선물 10만원 이하")
    assert gift.is_shopping_request and gift.needs_clarification
    choices = clarify_suggestions(gift)
    assert choices and all("10만 원 이하" in c and "부모님" in c for c in choices)
    assert "디퓨저" in " ".join(clarify_suggestions(rule_based_intent("3만 원대 집들이 선물")))


def test_no_external_ai_dependency():
    assert llm_module.get_llm() is None  # 기본 구성에는 외부 모델이 없다
    root = pathlib.Path(__file__).resolve().parents[1]
    sources = "".join(p.read_text() for p in [root / "pyproject.toml", root / ".env.example", *(root / "app").rglob("*.py")])
    assert "anthropic" not in sources.lower() and "openai" not in sources.lower() and "api_key" not in sources.lower().replace("coupang", "")


# ── 엔드투엔드 ─────────────────────────────────────────────────────────
async def test_ai_search_respects_budget_and_uses_only_real_results(client):
    body = (await client.post(f"{API}/ai/search", json={"query": "10만 원 이하 무선 이어폰 추천해 줘"})).json()
    assert body["mode"] == "rules" and body["intent"]["budget_max"] == 100000
    assert body["products"], body
    searched = {p["id"] for p in (await client.get(f"{API}/products/search", params={"q": "무선 이어폰"})).json()["products"]}
    for item in body["products"]:
        assert item["product"]["id"] in searched  # 검색되지 않은 상품은 추천에 나올 수 없다
        assert float(item["product"]["lowest_price"]) <= 130000  # 예산을 크게 넘는 상품 제외
        assert item["breakdown"]["reviews"] is None  # 리뷰 데이터 없음 → 점수 미반영
        assert 0 <= item["score"] <= 100
    top = body["products"][0]
    assert float(top["product"]["lowest_price"]) <= 100000 and not top["over_budget"]
    assert "케이스" not in top["product"]["name"]
    assert not any("케이스" in i["product"]["name"] for i in body["products"])  # 액세서리는 본품 후보가 있으면 제외
    assert any("리뷰" in n for n in body["notices"]) and any("샘플" in n for n in body["notices"])
    assert body["usage"]["remaining"] == body["usage"]["limit"] - 1


async def test_affiliate_status_does_not_change_ranking(client, db):
    query = {"query": "10만 원 이하 무선 이어폰 추천해 줘"}
    before = (await client.post(f"{API}/ai/search", json=query)).json()
    provider = await db.scalar(select(Provider).where(Provider.code == "mock"))
    assert not provider.data_policy.get("affiliate")
    provider.data_policy = {**provider.data_policy, "affiliate": True}
    await db.commit()
    after = (await client.post(f"{API}/ai/search", json=query)).json()
    assert any(o["is_affiliate"] for i in after["products"] for o in i["product"]["offers"])  # 제휴로 바뀐 것은 맞다
    ranking = lambda body: [(i["product"]["id"], i["score"], i["breakdown"]) for i in body["products"]]  # noqa: E731
    assert ranking(before) == ranking(after) and before["products"]  # 순위·점수는 그대로


async def test_stated_feature_changes_ranking_and_is_explained(client):
    body = (await client.post(f"{API}/ai/search", json={"query": "블투 이어폰 노캔 되는 걸로"})).json()
    top = body["products"][0]
    assert "노이즈캔슬링" in top["product"]["name"] and "노이즈캔슬링" in top["reason"]
    assert body["mode"] == "rules" and top["analysis_source"] == "rules"
    typo = (await client.post(f"{API}/ai/search", json={"query": "15만원 이하 무선 이어펀"})).json()
    assert typo["products"] and "'이어펀'은 '이어폰'으로 이해했어요" in typo["message"]


async def test_engine_handles_smalltalk_without_any_model(client):
    body = (await client.post(f"{API}/ai/search", json={"query": "오늘 날씨 어때?"})).json()
    assert body["products"] == [] and "상품" in body["message"] and body["mode"] == "rules"


async def test_vague_request_asks_instead_of_guessing(client):
    body = (await client.post(f"{API}/ai/search", json={"query": "부모님 선물 추천해 줘"})).json()
    assert body["clarifying_question"] and body["products"] == []
    assert body["suggestions"] and all("부모님" in s for s in body["suggestions"])  # 고를 수 있는 선택지를 함께 준다


async def test_no_results_is_reported_honestly(client):
    body = (await client.post(f"{API}/ai/search", json={"query": "존재하지않는상품XYZ 찾아줘"})).json()
    assert body["products"] == [] and "찾지 못했어요" in body["message"]


async def test_llm_hallucinated_products_are_dropped(client):
    def analysis(products):
        real = products[0]["product_id"]
        return Analysis(summary="요약입니다.", items=[
            ItemAnalysis(product_id=real, reason="조건에 맞아요", pros=["가볍다"], cons=["비싸다"], best_for="입문자"),
            ItemAnalysis(product_id=987654, reason="지어낸 상품", pros=["최고"], cons=[], best_for="모두"),
        ])
    fake = FakeLLM(intent=Intent(search_keyword="무선 이어폰", budget_max=100000), analysis=analysis)
    llm_module.set_llm_override(fake)
    body = (await client.post(f"{API}/ai/search", json={"query": "10만 원 이하 무선 이어폰"})).json()
    ids = [i["product"]["id"] for i in body["products"]]
    assert 987654 not in ids and body["mode"] == "llm" and body["message"] == "요약입니다."
    assert body["products"][0]["analysis_source"] == "llm" and body["products"][0]["best_for"] == "입문자"
    sent = fake.analyze_calls[0]
    assert all(set(p) >= {"product_id", "name", "price"} for p in sent)


async def test_llm_gets_no_product_data_when_provider_policy_forbids(client, db):
    provider = await db.scalar(select(Provider).where(Provider.code == "mock"))
    provider.data_policy = {**provider.data_policy, "ai_analysis": False}
    await db.commit()
    fake = FakeLLM(intent=Intent(search_keyword="무선 이어폰"), analysis=Analysis(summary="x", items=[]))
    llm_module.set_llm_override(fake)
    body = (await client.post(f"{API}/ai/search", json={"query": "무선 이어폰"})).json()
    assert fake.analyze_calls == [] and body["summary_source"] == "rules"
    assert all(i["analysis_source"] == "rules" for i in body["products"])
    assert any("약관" in n for n in body["notices"])


async def test_llm_failure_falls_back_to_rules(client):
    llm_module.set_llm_override(FakeLLM(fail=True))
    body = (await client.post(f"{API}/ai/search", json={"query": "10만 원 이하 무선 이어폰 추천해 줘"})).json()
    assert body["mode"] == "rules" and body["products"] and body["intent"]["budget_max"] == 100000
    assert any("기본 분석" in n for n in body["notices"])


async def test_llm_category_mismatch_cannot_inject_unrelated_products(client):
    """LLM 이 엉뚱한 검색어를 만들어도 결과는 그 검색어의 실제 검색 결과뿐이다."""
    llm_module.set_llm_override(FakeLLM(intent=Intent(search_keyword="로봇청소기", budget_max=400000)))
    body = (await client.post(f"{API}/ai/search", json={"query": "청소기 추천"})).json()
    assert body["products"] and all("로봇청소기" in i["product"]["name"] for i in body["products"])
    assert all(float(i["product"]["lowest_price"]) <= 400000 * 1.3 for i in body["products"])


async def test_non_shopping_request(client):
    llm_module.set_llm_override(FakeLLM(intent=Intent(is_shopping_request=False)))
    body = (await client.post(f"{API}/ai/search", json={"query": "오늘 날씨 어때?"})).json()
    assert body["products"] == [] and "상품" in body["message"]


async def test_conversation_followup_and_ownership(client):
    created = await client.post(f"{API}/ai/conversations", json={"message": "무선 이어폰 추천해 줘"})
    assert created.status_code == 201
    conv = created.json()
    assert [m["role"] for m in conv["messages"]] == ["user", "assistant"] and conv["messages"][1]["payload"]["products"]
    follow = await client.post(f"{API}/ai/conversations/{conv['id']}/messages", json={"content": "10만 원 이하로 더 싼 걸로"})
    payload = follow.json()["messages"][1]["payload"]
    assert payload["intent"]["search_keyword"] == "무선 이어폰" and payload["intent"]["budget_max"] == 100000
    assert all(float(i["product"]["lowest_price"]) <= 130000 for i in payload["products"])
    detail = (await client.get(f"{API}/ai/conversations/{conv['id']}")).json()
    assert len(detail["messages"]) == 4
    other = {"X-Device-Id": "another-device-9999"}
    assert (await client.get(f"{API}/ai/conversations/{conv['id']}", headers=other)).status_code == 404
    assert (await client.post(f"{API}/ai/conversations/{conv['id']}/messages", headers=other, json={"content": "hi"})).status_code == 404
    assert (await client.get(f"{API}/ai/conversations", headers=other)).json() == []
    assert len((await client.get(f"{API}/ai/conversations")).json()) == 1
    # 로그인 사용자의 대화는 같은 기기의 비로그인 요청으로 볼 수 없다
    headers = await signup(client)
    mine = (await client.post(f"{API}/ai/conversations", headers={"Authorization": headers["Authorization"]}, json={"message": "로봇청소기"})).json()
    assert (await client.get(f"{API}/ai/conversations/{mine['id']}")).status_code == 404


async def test_daily_quota(client, db):
    db.add(SystemSetting(key="limits", value={"guest_daily_ai_searches": 2}))
    await db.commit()
    codes = [(await client.post(f"{API}/ai/search", json={"query": "무선 이어폰"})).status_code for _ in range(3)]
    assert codes == [200, 200, 429]
    usage = (await client.get(f"{API}/ai/usage")).json()
    assert usage["remaining"] == 0 and usage["llm_enabled"] is False
    headers = await signup(client)  # 로그인하면 요금제 한도(20회)
    ok = await client.post(f"{API}/ai/search", headers={"Authorization": headers["Authorization"]}, json={"query": "무선 이어폰"})
    assert ok.status_code == 200 and ok.json()["usage"]["limit"] == 20


async def test_ai_requests_are_logged(client, db):
    await client.post(f"{API}/ai/search", json={"query": "무선 이어폰", "source": "voice"})
    row = await db.scalar(select(Search).order_by(Search.id.desc()))
    assert row.kind == "voice" and row.mode == "rules" and row.result_count >= 1 and row.latency_ms is not None


async def test_image_search_paths(client):
    none = (await client.post(f"{API}/ai/image-search", data={"ocr_text": "안녕하세요"})).json()
    assert none["recognized"] is False and none["products"] == [] and none["notices"]
    by_label = (await client.post(f"{API}/ai/image-search", data={"ocr_text": "블루투스 이어폰 충전 케이스 포함"})).json()
    assert by_label["recognized"] is True and by_label["match_certainty"] == "similar" and by_label["products"]
    by_text = (await client.post(f"{API}/ai/image-search", data={"ocr_text": "DEMO SOUND DS-NC7 Noise Cancelling"})).json()
    assert by_text["recognized"] is True and by_text["match_certainty"] == "likely"
    assert [i["product"]["model_number"] for i in by_text["products"]] == ["DS-NC7"]
    llm_module.set_llm_override(FakeLLM(image=ImageGuess(is_product=True, search_keyword="무선 이어폰", product_type="무선 이어폰", confidence="low")))
    png = b"\x89PNG\r\n\x1a\n" + b"0" * 64
    similar = (await client.post(f"{API}/ai/image-search", files={"image": ("a.png", png, "image/png")})).json()
    assert similar["recognized"] and similar["match_certainty"] == "similar" and any("단정할 수 없" in n for n in similar["notices"])
    bad = await client.post(f"{API}/ai/image-search", files={"image": ("a.gif", b"GIF89a", "image/gif")})
    assert bad.status_code == 415
    big = await client.post(f"{API}/ai/image-search", files={"image": ("a.png", b"0" * (5 * 1024 * 1024 + 10), "image/png")})
    assert big.status_code == 413
