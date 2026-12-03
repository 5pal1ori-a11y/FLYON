from fastapi import APIRouter
from sqlalchemy import delete, select

from .. import security
from ..deps import DB, CurrentUser
from ..models import AIConversation, Comparison, NotificationToken, Plan, Search, User, UserPreference
from ..schemas import (
    NotificationTokenIn,
    PlanOut,
    PreferencesOut,
    PreferencesPatch,
    SearchHistoryOut,
    UserOut,
    UserPatch,
)
from .auth import user_out

router = APIRouter(tags=["사용자"])


@router.get("/users/me", response_model=UserOut)
async def me(user: CurrentUser):
    return user_out(user)


@router.patch("/users/me", response_model=UserOut)
async def update_me(body: UserPatch, user: CurrentUser, db: DB):
    if body.display_name is not None:
        user.display_name = body.display_name.strip() or None
    await db.commit()
    return user_out(user)


@router.delete("/users/me", status_code=204, summary="회원 탈퇴(모든 개인 데이터 삭제)")
async def delete_me(user: CurrentUser, db: DB):
    if user.apple_refresh_token:
        await security.apple_revoke(user.apple_refresh_token)
    # FK ON DELETE CASCADE 로 설정·관심·알림·대화·검색 기록·토큰이 함께 삭제된다.
    # 제휴 클릭 통계는 user_id 만 NULL 로 바뀌어 익명 통계로 남는다.
    await db.execute(delete(User).where(User.id == user.id))
    await db.commit()


async def _prefs(db, user: User) -> UserPreference:
    prefs = await db.get(UserPreference, user.id)
    if prefs is None:
        prefs = UserPreference(user_id=user.id)
        db.add(prefs)
        await db.flush()
    return prefs


@router.get("/users/preferences", response_model=PreferencesOut)
async def get_preferences(user: CurrentUser, db: DB):
    prefs = await _prefs(db, user)
    await db.commit()
    return prefs


@router.patch("/users/preferences", response_model=PreferencesOut)
async def patch_preferences(body: PreferencesPatch, user: CurrentUser, db: DB):
    prefs = await _prefs(db, user)
    data = body.model_dump(exclude_unset=True, exclude={"clear_budget"})
    for key, value in data.items():
        if value is None and key not in ("budget_min", "budget_max"):
            continue
        if isinstance(value, list):
            value = [str(v).strip()[:40] for v in value if str(v).strip()]
        setattr(prefs, key, value)
    if body.clear_budget:
        prefs.budget_min = prefs.budget_max = None
    await db.commit()
    await db.refresh(prefs)
    return prefs


@router.get("/users/searches", response_model=list[SearchHistoryOut], summary="검색 기록")
async def search_history(user: CurrentUser, db: DB, limit: int = 30):
    rows = await db.scalars(select(Search).where(Search.user_id == user.id).order_by(Search.id.desc()).limit(min(limit, 100)))
    return rows.all()


@router.delete("/users/searches", status_code=204, summary="검색 기록·AI 대화·비교 기록 전체 삭제")
async def clear_history(user: CurrentUser, db: DB):
    await db.execute(delete(Search).where(Search.user_id == user.id))
    await db.execute(delete(AIConversation).where(AIConversation.user_id == user.id))
    await db.execute(delete(Comparison).where(Comparison.user_id == user.id))
    await db.commit()


@router.post("/notifications/tokens", status_code=204, summary="APNs 기기 토큰 등록")
async def register_token(body: NotificationTokenIn, user: CurrentUser, db: DB):
    row = await db.scalar(select(NotificationToken).where(NotificationToken.token == body.token))
    if row is None:
        db.add(NotificationToken(user_id=user.id, token=body.token, environment=body.environment))
    else:
        row.user_id, row.environment = user.id, body.environment
    await db.commit()


@router.delete("/notifications/tokens/{token}", status_code=204)
async def unregister_token(token: str, user: CurrentUser, db: DB):
    await db.execute(delete(NotificationToken).where(NotificationToken.token == token, NotificationToken.user_id == user.id))
    await db.commit()


@router.get("/plans", response_model=list[PlanOut], tags=["구독"], summary="요금제 목록")
async def plans(db: DB):
    return (await db.scalars(select(Plan).where(Plan.is_active.is_(True)).order_by(Plan.sort_order))).all()
