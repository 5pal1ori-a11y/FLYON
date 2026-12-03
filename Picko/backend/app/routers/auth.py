from datetime import UTC, datetime

from fastapi import APIRouter
from sqlalchemy import select

from .. import security
from ..deps import DB, rate_limit
from ..errors import ApiError
from ..models import User, UserPreference
from ..schemas import AppleAuthIn, EmailAuthIn, RefreshIn, TokenOut, UserOut

router = APIRouter(prefix="/auth", tags=["인증"], dependencies=[rate_limit("auth", 10)])


def user_out(user: User) -> UserOut:
    out = UserOut.model_validate(user)
    out.has_apple = user.apple_sub is not None
    return out


async def _tokens(db, user: User) -> TokenOut:
    access, ttl = security.create_access_token(user)
    refresh = await security.issue_refresh_token(db, user)
    await db.commit()
    return TokenOut(access_token=access, refresh_token=refresh, expires_in=ttl, user=user_out(user))


def _require_consents(body) -> None:
    if not (body.agree_terms and body.agree_privacy and body.confirm_age_14):
        raise ApiError(422, "consent_required", "만 14세 이상 확인과 이용약관·개인정보 처리방침 동의가 필요해요.")


def _stamp_consents(user: User) -> None:
    now = datetime.now(UTC)
    user.terms_agreed_at = user.privacy_agreed_at = user.age_confirmed_at = now


@router.post("/email", response_model=TokenOut, summary="이메일 회원가입/로그인")
async def email_auth(body: EmailAuthIn, db: DB):
    email = body.email.lower()
    user = await db.scalar(select(User).where(User.email == email))
    if body.mode == "signup":
        if user is not None:
            raise ApiError(409, "email_taken", "이미 가입된 이메일이에요. 로그인해 주세요.")
        _require_consents(body)
        user = User(email=email, password_hash=security.hash_password(body.password), display_name=body.display_name)
        _stamp_consents(user)
        db.add(user)
        await db.flush()
        db.add(UserPreference(user_id=user.id))
    else:
        if user is None or not user.password_hash or not security.verify_password(body.password, user.password_hash):
            raise ApiError(401, "invalid_credentials", "이메일 또는 비밀번호가 맞지 않아요.")
        if not user.is_active:
            raise ApiError(403, "account_disabled", "사용이 중지된 계정이에요.")
    return await _tokens(db, user)


@router.post("/apple", response_model=TokenOut, summary="Apple 로그인")
async def apple_auth(body: AppleAuthIn, db: DB):
    claims = await security.verify_apple_identity_token(body.identity_token)
    sub = claims["sub"]
    user = await db.scalar(select(User).where(User.apple_sub == sub))
    if user is None:
        _require_consents(body)
        email = (claims.get("email") or "").lower() or None
        if email and await db.scalar(select(User).where(User.email == email)):
            email = None  # 같은 이메일의 이메일 계정이 있으면 자동 연결하지 않는다(계정 탈취 방지)
        user = User(apple_sub=sub, email=email, display_name=body.display_name)
        _stamp_consents(user)
        db.add(user)
        await db.flush()
        db.add(UserPreference(user_id=user.id))
    elif not user.is_active:
        raise ApiError(403, "account_disabled", "사용이 중지된 계정이에요.")
    if body.authorization_code:
        refresh = await security.apple_exchange_code(body.authorization_code)
        if refresh:
            user.apple_refresh_token = refresh
    return await _tokens(db, user)


@router.post("/refresh", response_model=TokenOut, summary="토큰 갱신(리프레시 토큰은 1회용)")
async def refresh(body: RefreshIn, db: DB):
    rotated = await security.rotate_refresh_token(db, body.refresh_token)
    if rotated is None:
        await db.commit()
        raise ApiError(401, "invalid_refresh_token", "로그인이 만료됐어요. 다시 로그인해 주세요.")
    user, new_refresh = rotated
    access, ttl = security.create_access_token(user)
    await db.commit()
    return TokenOut(access_token=access, refresh_token=new_refresh, expires_in=ttl, user=user_out(user))


@router.post("/logout", status_code=204, summary="로그아웃(리프레시 토큰 폐기)")
async def logout(body: RefreshIn, db: DB):
    await security.revoke_refresh_token(db, body.refresh_token)
    await db.commit()
