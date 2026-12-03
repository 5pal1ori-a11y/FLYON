"""LLM Provider Adapter. 특정 공급자에 묶이지 않도록 인터페이스를 분리한다.

LLM 은 (1) 의도 분석 (2) 사진 속 상품 설명 (3) 검색된 상품에 대한 설명 작성에만 쓴다.
상품·가격을 '만들어 내는' 용도로는 쓰지 않는다. 호출 실패 시 호출부가 규칙 기반으로 대체한다.
"""
import base64
import json
import logging
from abc import ABC, abstractmethod

from pydantic import BaseModel, Field

from ..config import get_settings
from .intent import Intent

log = logging.getLogger("picko.llm")


class ImageGuess(BaseModel):
    is_product: bool = Field(description="사진에 구매할 수 있는 상품이 보이는가")
    search_keyword: str = Field(default="", description="이 상품을 쇼핑몰에서 찾을 검색어(한국어). 확실한 브랜드·모델명이 보이면 포함")
    product_type: str | None = None
    brand: str | None = Field(default=None, description="로고·글자로 확인되는 경우에만")
    model: str | None = Field(default=None, description="사진의 글자로 확인되는 경우에만")
    confidence: str = Field(default="low", description="high: 브랜드와 모델을 글자로 확인 / medium: 유형과 브랜드 / low: 유형만 추정")


class ItemAnalysis(BaseModel):
    product_id: int
    reason: str = Field(description="이 사용자 조건에 왜 맞는지 한두 문장")
    pros: list[str] = Field(description="장점 1~3개")
    cons: list[str] = Field(description="단점·주의점 1~3개")
    best_for: str = Field(description="어떤 사람에게 맞는지 한 구절")


class Analysis(BaseModel):
    summary: str = Field(description="전체 추천 요약 2~3문장")
    items: list[ItemAnalysis]


class LLMProvider(ABC):
    name: str

    @abstractmethod
    async def parse_intent(self, message: str, previous: Intent | None, history: list[dict]) -> Intent | None: ...

    @abstractmethod
    async def describe_image(self, image: bytes, media_type: str, hint: str | None) -> ImageGuess | None: ...

    @abstractmethod
    async def analyze(self, intent: Intent, products: list[dict]) -> Analysis | None: ...


INTENT_SYSTEM = """당신은 한국 온라인 쇼핑 서비스의 '구매 의도 분석기'입니다. 사용자의 말을 읽고 검색 조건을 구조화합니다.

원칙
- 상품을 추천하거나 상품명을 지어내지 않습니다. 검색 조건만 만듭니다. 실제 상품은 이후 단계에서 쇼핑 데이터 공급처 검색으로 가져옵니다.
- search_keyword 는 쇼핑몰 검색창에 그대로 넣을 짧은 명사구입니다(예: "무선 이어폰", "로봇청소기"). 예산·용도·수식어는 넣지 않습니다.
- 금액은 원 단위 정수로 바꿉니다. "15만 원 이하" → budget_max 150000. "10만 원대" → budget_min 100000, budget_max 199999.
- 사용자가 말하지 않은 브랜드·조건을 추가하지 않습니다. priorities 는 말에서 합리적으로 읽히는 것만 고릅니다.
- 이전 검색 조건이 주어지고 이번 말이 그 연장선(예: "더 싼 걸로", "삼성 걸로")이면 이전 조건을 이어받아 바뀐 부분만 반영합니다. 새 상품을 말하면 새로 만듭니다.
- 어떤 상품인지 한 가지로 좁힐 수 없을 때(예: "부모님 선물 추천해 줘")만 needs_clarification 을 true 로 하고, 고르기 쉬운 선택지를 담은 질문을 한 문장으로 씁니다. 상품 유형이 드러나면 되묻지 말고 검색 조건을 만듭니다.
- 쇼핑과 무관한 말이면 is_shopping_request 를 false 로 합니다."""

IMAGE_SYSTEM = """사진 속 상품을 쇼핑 검색어로 바꾸는 역할입니다. 사진에서 실제로 보이는 것만 근거로 합니다.
글자·로고로 확인되지 않는 브랜드나 모델명은 추측해서 쓰지 않습니다. 확인되지 않으면 상품 유형과 눈에 보이는 특징(색, 형태)만으로 검색어를 만듭니다."""

ANALYSIS_SYSTEM = """당신은 쇼핑 추천 결과를 설명하는 역할입니다. 아래에 사용자의 조건과, 쇼핑 데이터 공급처에서 방금 검색된 상품 목록이 JSON 으로 주어집니다.

원칙
- 목록에 있는 상품만 다룹니다. product_id 는 주어진 값만 씁니다. 목록에 없는 상품을 언급하지 않습니다.
- 가격·판매처·배송비·브랜드 같은 사실은 주어진 값만 씁니다. 값이 없으면 "확인되지 않음"으로 다룹니다. 평점·리뷰 수·판매량은 데이터에 없으므로 언급하지 않습니다.
- 상품명에서 읽히는 특징(예: 노이즈캔슬링, 용량)은 "상품명 기준"으로 말할 수 있습니다. 주어지지 않은 사양을 단정하지 않습니다.
- 점수와 순위는 이미 계산되어 있습니다. 순위를 바꾸지 말고 이유를 사용자 조건에 맞춰 풀어 씁니다.
- 한국어 해요체로 짧고 구체적으로 씁니다. 과장된 표현을 쓰지 않습니다."""


class AnthropicLLM(LLMProvider):
    name = "anthropic"

    def __init__(self) -> None:
        from anthropic import AsyncAnthropic
        settings = get_settings()
        self._client = AsyncAnthropic(api_key=settings.anthropic_api_key, timeout=30.0, max_retries=1)
        self._model = settings.llm_model

    async def _parse(self, system: str, content, schema, max_tokens: int = 4000):
        try:
            response = await self._client.messages.parse(
                model=self._model, max_tokens=max_tokens, system=system,
                messages=[{"role": "user", "content": content}],
                output_config={"effort": "low"}, output_format=schema,
            )
        except Exception as exc:  # 네트워크·한도·인증 등 — 호출부가 규칙 기반으로 대체
            log.warning("LLM 호출 실패: %s", exc.__class__.__name__)
            return None
        if response.stop_reason in ("refusal", "max_tokens"):
            log.warning("LLM 응답 중단: %s", response.stop_reason)
            return None
        return response.parsed_output

    async def parse_intent(self, message: str, previous: Intent | None, history: list[dict]) -> Intent | None:
        parts = []
        if previous is not None:
            parts.append("이전 검색 조건:\n" + previous.model_dump_json(exclude_none=True))
        if history:
            recent = "\n".join(f"{m['role']}: {m['content'][:300]}" for m in history[-6:])
            parts.append("최근 대화:\n" + recent)
        parts.append("사용자의 이번 말:\n" + message)
        return await self._parse(INTENT_SYSTEM, "\n\n".join(parts), Intent, 2000)

    async def describe_image(self, image: bytes, media_type: str, hint: str | None) -> ImageGuess | None:
        content = [
            {"type": "image", "source": {"type": "base64", "media_type": media_type, "data": base64.standard_b64encode(image).decode()}},
            {"type": "text", "text": "이 사진의 상품을 찾을 검색어를 만들어 주세요." + (f"\n기기에서 인식한 글자: {hint[:500]}" if hint else "")},
        ]
        return await self._parse(IMAGE_SYSTEM, content, ImageGuess, 2000)

    async def analyze(self, intent: Intent, products: list[dict]) -> Analysis | None:
        payload = {"user_conditions": intent.model_dump(exclude_none=True), "products": products}
        return await self._parse(ANALYSIS_SYSTEM, json.dumps(payload, ensure_ascii=False, default=str), Analysis, 6000)


_override: LLMProvider | None = None


def set_llm_override(llm: LLMProvider | None) -> None:
    """테스트용."""
    global _override
    _override = llm


def get_llm() -> LLMProvider | None:
    if _override is not None:
        return _override
    settings = get_settings()
    if settings.llm_provider.lower() == "anthropic" and settings.anthropic_api_key:
        return AnthropicLLM()
    return None
