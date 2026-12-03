"""외부 언어 모델을 붙일 때 쓰는 확장 지점(인터페이스만 있고 구현체는 없다).

Picko 는 외부 AI API 를 쓰지 않고 자체 엔진(intent · knowledge · scoring · explain)으로 동작한다.
나중에 직접 학습한 모델이나 다른 모델을 붙이고 싶으면 LLMProvider 를 구현해 set_llm_override 로 등록하면 되고,
그 경우에도 (1) 상품·가격을 만들어 내지 못하고 (2) 공급처 약관이 허용할 때만 상품 정보를 받으며
(3) 실패하면 자체 엔진으로 대체된다는 방어 로직(orchestrator.py)이 그대로 적용된다. 테스트는 이 지점에 가짜 모델을 끼워 검증한다.
"""
from abc import ABC, abstractmethod

from pydantic import BaseModel, Field

from .intent import Intent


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


_override: LLMProvider | None = None


def set_llm_override(llm: LLMProvider | None) -> None:
    """모델 등록(테스트, 또는 자체 모델을 붙일 때)."""
    global _override
    _override = llm


def get_llm() -> LLMProvider | None:
    """기본값은 None: Picko 는 외부 AI API 없이 자체 엔진으로 동작한다."""
    return _override
