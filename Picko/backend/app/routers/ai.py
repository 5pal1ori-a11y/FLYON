import time
from typing import Annotated

from fastapi import APIRouter, File, Form, Request, UploadFile
from pydantic import BaseModel, Field
from sqlalchemy import delete, select

from ..ai import knowledge, orchestrator
from ..ai import llm as llm_module
from ..ai.intent import Intent
from ..catalog import extract_model_number
from ..deps import DB, DeviceId, OptionalUser, ai_usage, consume_ai_quota, rate_limit
from ..errors import ApiError, not_found
from ..models import AIConversation, AIMessage, UserPreference
from .catalog import _log_search

router = APIRouter(prefix="/ai", tags=["AI"], dependencies=[rate_limit("ai", 20)])
MAX_IMAGE_BYTES = 5 * 1024 * 1024
IMAGE_TYPES = {"image/jpeg", "image/png", "image/webp"}
SIMILAR_NOTICE = "사진과 똑같은 상품이라고 단정할 수 없어요. 비슷한 상품을 검색한 결과예요."


class AISearchIn(BaseModel):
    query: str = Field(min_length=1, max_length=500, examples=["부모님 선물로 15만 원 이하 무선 이어폰 찾아줘"])
    source: str = Field(default="text", pattern="^(text|voice)$")


class ConversationIn(BaseModel):
    message: str | None = Field(default=None, min_length=1, max_length=500)
    source: str = Field(default="text", pattern="^(text|voice)$")


class MessageIn(BaseModel):
    content: str = Field(min_length=1, max_length=500)
    source: str = Field(default="text", pattern="^(text|voice)$")


async def _prefs(db, user) -> UserPreference | None:
    return await db.get(UserPreference, user.id) if user else None


async def _answer(db, request, user, device, text: str, *, kind: str, previous: Intent | None = None, history=None,
                  forced_intent: Intent | None = None, notices: list[str] | None = None) -> dict:
    usage = await consume_ai_quota(db, request, user, device)
    started = time.monotonic()
    error = None
    try:
        result = await orchestrator.run(db, text, previous=previous, history=history, preferences=await _prefs(db, user),
                                        forced_intent=forced_intent, extra_notices=notices)
    except Exception as exc:
        error = exc.__class__.__name__
        await db.rollback()
        await _log_search(db, user, device, text, kind, 0, {}, mode=None, error=error)
        raise ApiError(502, "ai_failed", "검색 중 문제가 생겼어요. 잠시 후 다시 시도해 주세요.") from exc
    result["usage"] = usage
    await _log_search(db, user, device, text, kind, len(result["products"]), {"intent": result["intent"]},
                      latency_ms=int((time.monotonic() - started) * 1000), mode=result["mode"])
    return result


@router.get("/usage", summary="오늘 AI 검색 사용량")
async def usage(db: DB, request: Request, user: OptionalUser, device: DeviceId):
    info = await ai_usage(db, request, user, device)
    info["llm_enabled"] = llm_module.get_llm() is not None
    return info


@router.post("/search", summary="자연어 AI 상품 검색(단발)")
async def ai_search(body: AISearchIn, db: DB, request: Request, user: OptionalUser, device: DeviceId):
    return await _answer(db, request, user, device, body.query.strip(), kind="voice" if body.source == "voice" else "ai")


@router.post("/image-search", summary="사진으로 상품 검색")
async def image_search(
    db: DB, request: Request, user: OptionalUser, device: DeviceId,
    image: Annotated[UploadFile | None, File(description="JPEG/PNG/WebP, 5MB 이하")] = None,
    ocr_text: Annotated[str | None, Form(max_length=2000, description="기기(Vision)에서 인식한 글자")] = None,
):
    keyword, certainty, guess = "", "similar", None
    llm = llm_module.get_llm()
    if image is not None and llm is not None:
        if image.content_type not in IMAGE_TYPES:
            raise ApiError(415, "unsupported_image", "JPEG, PNG, WebP 사진만 사용할 수 있어요.")
        data = await image.read(MAX_IMAGE_BYTES + 1)
        if len(data) > MAX_IMAGE_BYTES:
            raise ApiError(413, "image_too_large", "사진이 너무 커요(최대 5MB).")
        guess = await llm.describe_image(data, image.content_type, ocr_text)  # 사진은 저장하지 않는다
        if guess is not None and guess.is_product and guess.search_keyword.strip():
            keyword = guess.search_keyword.strip()[:80]
            certainty = "likely" if guess.confidence == "high" else "similar"
    if not keyword and ocr_text:
        model = extract_model_number(ocr_text)
        if model:
            keyword, certainty = model, "likely"
        else:
            # 모델명은 없지만 포장·라벨에 상품 종류나 브랜드가 적혀 있으면 그것으로 '비슷한 상품'을 찾는다
            found = knowledge.find_product_type(ocr_text)
            if found is not None and not found.corrected:
                brand = knowledge.find_brands(ocr_text)[:1]
                keyword, certainty = " ".join([*brand, found.type.keyword]), "similar"
    if not keyword:
        reason = "사진에서 상품을 알아보지 못했어요." if llm is not None else "사진에서 상품명이나 모델명 글자를 찾지 못했어요."
        return {
            "recognized": False, "message": f"{reason} 찾는 상품을 글자로 입력해 주세요.", "products": [], "providers": [],
            "notices": [] if llm is not None else ["사진 검색은 사진 속 글자(모델명·상품 종류)를 읽어서 찾아요. 글자가 보이게 다시 찍거나 상품명을 입력해 주세요."],
            "data_status": "ok", "mode": "llm" if llm else "rules", "match_certainty": None, "intent": None, "conditions": [],
            "clarifying_question": None, "suggestions": [], "understanding": None,
        }
    notices = [SIMILAR_NOTICE] if certainty == "similar" else ["사진의 글자로 찾은 결과예요. 구매 전에 모델명이 맞는지 확인해 주세요."]
    intent = Intent(search_keyword=keyword, product_type=guess.product_type if guess else None)
    result = await _answer(db, request, user, device, keyword, kind="image", forced_intent=intent, notices=notices)
    result["recognized"], result["match_certainty"] = True, certainty
    result["mode"] = "llm" if guess is not None else "rules"
    return result


# ── 대화 ───────────────────────────────────────────────────────────────
def _owns(conv: AIConversation, user, device) -> bool:
    if conv.user_id is not None:
        return user is not None and conv.user_id == user.id
    return device is not None and conv.device_id == device


async def _conversation(db, conversation_id: int, user, device) -> AIConversation:
    conv = await db.get(AIConversation, conversation_id)
    if conv is None or not _owns(conv, user, device):
        raise not_found("대화")
    return conv


def _conv_out(conv: AIConversation, messages: list[AIMessage] | None = None) -> dict:
    out = {"id": conv.id, "title": conv.title, "created_at": conv.created_at, "updated_at": conv.updated_at}
    if messages is not None:
        out["messages"] = [_msg_out(m) for m in messages]
    return out


def _msg_out(m: AIMessage) -> dict:
    return {"id": m.id, "role": m.role, "content": m.content, "payload": m.payload or None, "created_at": m.created_at}


async def _send(db, request, conv: AIConversation, user, device, content: str, source: str) -> list[AIMessage]:
    history_rows = (await db.scalars(select(AIMessage).where(AIMessage.conversation_id == conv.id).order_by(AIMessage.id.desc()).limit(6))).all()
    history = [{"role": m.role, "content": m.content} for m in reversed(history_rows)]
    previous = Intent.model_validate(conv.state["intent"]) if conv.state.get("intent") else None
    result = await _answer(db, request, user, device, content, kind="voice" if source == "voice" else "ai", previous=previous, history=history)
    user_msg = AIMessage(conversation_id=conv.id, role="user", content=content, payload={"source": source})
    bot_msg = AIMessage(conversation_id=conv.id, role="assistant", content=result["message"], payload=result)
    db.add_all([user_msg, bot_msg])
    if result["intent"].get("search_keyword"):
        conv.state = {"intent": result["intent"]}
    if not conv.title:
        conv.title = content[:60]
    await db.commit()
    return [user_msg, bot_msg]


@router.post("/conversations", status_code=201, summary="대화 시작(첫 메시지를 함께 보낼 수 있음)")
async def create_conversation(body: ConversationIn, db: DB, request: Request, user: OptionalUser, device: DeviceId):
    if user is None and device is None:
        raise ApiError(400, "device_required", "X-Device-Id 헤더가 필요해요.")
    conv = AIConversation(user_id=user.id if user else None, device_id=None if user else device, state={})
    db.add(conv)
    await db.commit()
    messages = await _send(db, request, conv, user, device, body.message.strip(), body.source) if body.message else []
    return _conv_out(conv, messages)


@router.get("/conversations", summary="대화 목록")
async def list_conversations(db: DB, user: OptionalUser, device: DeviceId, limit: int = 30):
    if user is not None:
        where = AIConversation.user_id == user.id
    elif device is not None:
        where = (AIConversation.user_id.is_(None)) & (AIConversation.device_id == device)
    else:
        return []
    rows = await db.scalars(select(AIConversation).where(where).order_by(AIConversation.updated_at.desc()).limit(min(limit, 100)))
    return [_conv_out(c) for c in rows.all() if c.title]


@router.get("/conversations/{conversation_id}", summary="대화 상세")
async def get_conversation(conversation_id: int, db: DB, user: OptionalUser, device: DeviceId):
    conv = await _conversation(db, conversation_id, user, device)
    messages = (await db.scalars(select(AIMessage).where(AIMessage.conversation_id == conv.id).order_by(AIMessage.id))).all()
    return _conv_out(conv, list(messages))


@router.post("/conversations/{conversation_id}/messages", summary="메시지 보내기 → AI 응답")
async def send_message(conversation_id: int, body: MessageIn, db: DB, request: Request, user: OptionalUser, device: DeviceId):
    conv = await _conversation(db, conversation_id, user, device)
    messages = await _send(db, request, conv, user, device, body.content.strip(), body.source)
    return {"messages": [_msg_out(m) for m in messages]}


@router.delete("/conversations/{conversation_id}", status_code=204)
async def delete_conversation(conversation_id: int, db: DB, user: OptionalUser, device: DeviceId):
    conv = await _conversation(db, conversation_id, user, device)
    await db.execute(delete(AIConversation).where(AIConversation.id == conv.id))
    await db.commit()
