import hashlib
import secrets
import time
from datetime import UTC, datetime, timedelta

import httpx
import jwt
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from .config import get_settings
from .errors import ApiError
from .models import RefreshToken, User

_hasher = PasswordHasher()
APPLE_ISSUER = "https://appleid.apple.com"
APPLE_KEYS_URL = "https://appleid.apple.com/auth/keys"
_apple_keys: tuple[float, dict] | None = None
_apple_keys_override: dict | None = None  # 테스트용


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password: str, hashed: str) -> bool:
    try:
        return _hasher.verify(hashed, password)
    except (VerifyMismatchError, Exception):
        return False


def create_access_token(user: User) -> tuple[str, int]:
    s = get_settings()
    ttl = s.access_token_minutes * 60
    now = int(time.time())
    token = jwt.encode({"sub": str(user.id), "typ": "access", "iat": now, "exp": now + ttl}, s.jwt_secret, algorithm="HS256")
    return token, ttl


def decode_access_token(token: str) -> int | None:
    try:
        payload = jwt.decode(token, get_settings().jwt_secret, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if payload.get("typ") != "access":
        return None
    try:
        return int(payload["sub"])
    except (KeyError, ValueError):
        return None


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


async def issue_refresh_token(db: AsyncSession, user: User) -> str:
    token = secrets.token_urlsafe(48)
    db.add(RefreshToken(
        user_id=user.id, token_hash=_hash_token(token),
        expires_at=datetime.now(UTC) + timedelta(days=get_settings().refresh_token_days),
    ))
    return token


async def rotate_refresh_token(db: AsyncSession, token: str) -> tuple[User, str] | None:
    """리프레시 토큰은 1회용. 사용 즉시 폐기하고 새 토큰을 발급한다."""
    row = await db.scalar(select(RefreshToken).where(RefreshToken.token_hash == _hash_token(token)))
    now = datetime.now(UTC)
    if row is None or row.revoked_at is not None or row.expires_at < now:
        return None
    user = await db.get(User, row.user_id)
    if user is None or not user.is_active:
        return None
    row.revoked_at = now
    return user, await issue_refresh_token(db, user)


async def revoke_refresh_token(db: AsyncSession, token: str) -> None:
    row = await db.scalar(select(RefreshToken).where(RefreshToken.token_hash == _hash_token(token)))
    if row is not None and row.revoked_at is None:
        row.revoked_at = datetime.now(UTC)


# ── Apple 로그인 ───────────────────────────────────────────────────────
def set_apple_keys_override(jwks: dict | None) -> None:
    global _apple_keys_override
    _apple_keys_override = jwks


async def _apple_jwks() -> dict:
    global _apple_keys
    if _apple_keys_override is not None:
        return _apple_keys_override
    if _apple_keys and _apple_keys[0] > time.time():
        return _apple_keys[1]
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(APPLE_KEYS_URL)
            resp.raise_for_status()
    except httpx.HTTPError as exc:
        raise ApiError(503, "apple_unavailable", "Apple 로그인 서버에 연결하지 못했어요. 잠시 후 다시 시도해 주세요.") from exc
    _apple_keys = (time.time() + 86400, resp.json())
    return _apple_keys[1]


async def verify_apple_identity_token(identity_token: str) -> dict:
    """Apple identity token(JWT)의 서명·발급자·대상(aud=번들 ID)·만료를 검증하고 클레임을 돌려준다."""
    invalid = ApiError(401, "invalid_apple_token", "Apple 로그인 정보를 확인하지 못했어요.")
    try:
        header = jwt.get_unverified_header(identity_token)
    except jwt.PyJWTError as exc:
        raise invalid from exc
    key = next((k for k in (await _apple_jwks()).get("keys", []) if k.get("kid") == header.get("kid")), None)
    if key is None:
        raise invalid
    try:
        return jwt.decode(
            identity_token, jwt.PyJWK(key).key, algorithms=["RS256"],
            audience=get_settings().apple_bundle_id, issuer=APPLE_ISSUER,
        )
    except jwt.PyJWTError as exc:
        raise invalid from exc


def _apple_client_secret() -> str | None:
    s = get_settings()
    if not (s.apple_team_id and s.apple_key_id and s.apple_private_key):
        return None
    now = int(time.time())
    return jwt.encode(
        {"iss": s.apple_team_id, "iat": now, "exp": now + 300, "aud": APPLE_ISSUER, "sub": s.apple_bundle_id},
        s.apple_private_key.replace("\\n", "\n"), algorithm="ES256", headers={"kid": s.apple_key_id},
    )


async def apple_exchange_code(authorization_code: str) -> str | None:
    """authorization code → Apple refresh token (탈퇴 시 revoke 에 필요). 키가 없으면 None."""
    secret = _apple_client_secret()
    if secret is None:
        return None
    data = {"client_id": get_settings().apple_bundle_id, "client_secret": secret, "code": authorization_code, "grant_type": "authorization_code"}
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.post(f"{APPLE_ISSUER}/auth/token", data=data)
        return resp.json().get("refresh_token") if resp.status_code == 200 else None
    except (httpx.HTTPError, ValueError):
        return None


async def apple_revoke(refresh_token: str) -> bool:
    secret = _apple_client_secret()
    if secret is None:
        return False
    data = {"client_id": get_settings().apple_bundle_id, "client_secret": secret, "token": refresh_token, "token_type_hint": "refresh_token"}
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            return (await client.post(f"{APPLE_ISSUER}/auth/revoke", data=data)).status_code == 200
    except httpx.HTTPError:
        return False
