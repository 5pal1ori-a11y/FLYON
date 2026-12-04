import time

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from sqlalchemy import func, select

from app import security
from app.models import AIConversation, Search, User, Wishlist
from tests.conftest import search_ids, signup

API = "/api/v1"


async def test_signup_requires_consents(client):
    resp = await client.post(f"{API}/auth/email", json={"mode": "signup", "email": "a@example.com", "password": "password-1234"})
    assert resp.status_code == 422 and resp.json()["error"]["code"] == "consent_required"


async def test_signup_login_me_and_duplicate(client):
    headers = await signup(client)
    me = await client.get(f"{API}/users/me", headers=headers)
    assert me.status_code == 200 and me.json()["email"] == "user@example.com" and me.json()["tier"] == "free"
    dup = await client.post(f"{API}/auth/email", json={"mode": "signup", "email": "USER@example.com", "password": "password-1234",
                                                         "agree_terms": True, "agree_privacy": True, "confirm_age_14": True})
    assert dup.status_code == 409
    bad = await client.post(f"{API}/auth/email", json={"mode": "login", "email": "user@example.com", "password": "wrong-password"})
    assert bad.status_code == 401 and bad.json()["error"]["code"] == "invalid_credentials"
    ok = await client.post(f"{API}/auth/email", json={"mode": "login", "email": "user@example.com", "password": "password-1234"})
    assert ok.status_code == 200


async def test_password_is_hashed(client, db):
    await signup(client)
    user = await db.scalar(select(User).where(User.email == "user@example.com"))
    assert user.password_hash.startswith("$argon2") and "password-1234" not in user.password_hash
    assert user.terms_agreed_at and user.privacy_agreed_at and user.age_confirmed_at


async def test_refresh_rotation_and_logout(client):
    headers = await signup(client)
    first = await client.post(f"{API}/auth/refresh", json={"refresh_token": headers["_refresh"]})
    assert first.status_code == 200
    new_refresh = first.json()["refresh_token"]
    reused = await client.post(f"{API}/auth/refresh", json={"refresh_token": headers["_refresh"]})
    assert reused.status_code == 401  # 1회용
    assert (await client.post(f"{API}/auth/logout", json={"refresh_token": new_refresh})).status_code == 204
    assert (await client.post(f"{API}/auth/refresh", json={"refresh_token": new_refresh})).status_code == 401


async def test_protected_endpoints_require_token(client):
    for method, path in [("get", "/users/me"), ("get", "/wishlists"), ("get", "/price-alerts"), ("get", "/users/preferences"), ("get", "/admin/dashboard")]:
        assert (await getattr(client, method)(f"{API}{path}")).status_code == 401
    forged = jwt.encode({"sub": "1", "typ": "access", "exp": int(time.time()) + 60}, "wrong-secret-wrong-secret-wrong-secret", algorithm="HS256")
    assert (await client.get(f"{API}/users/me", headers={"Authorization": f"Bearer {forged}"})).status_code == 401


async def test_apple_login_verifies_token(client):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    jwk = jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key(), as_dict=True) | {"kid": "k1", "alg": "RS256", "use": "sig"}
    security.set_apple_keys_override({"keys": [jwk]})
    try:
        now = int(time.time())
        claims = {"iss": "https://appleid.apple.com", "aud": "com.flight.flyon", "sub": "apple-user-1", "email": "apple@example.com", "iat": now, "exp": now + 300}
        token = jwt.encode(claims, key, algorithm="RS256", headers={"kid": "k1"})
        consent = {"agree_terms": True, "agree_privacy": True, "confirm_age_14": True}
        resp = await client.post(f"{API}/auth/apple", json={"identity_token": token, **consent})
        assert resp.status_code == 200 and resp.json()["user"]["has_apple"] is True
        again = await client.post(f"{API}/auth/apple", json={"identity_token": token})  # 재로그인은 동의 불필요
        assert again.status_code == 200 and again.json()["user"]["id"] == resp.json()["user"]["id"]
        wrong_aud = jwt.encode({**claims, "aud": "com.other.app"}, key, algorithm="RS256", headers={"kid": "k1"})
        assert (await client.post(f"{API}/auth/apple", json={"identity_token": wrong_aud, **consent})).status_code == 401
        other_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        forged = jwt.encode(claims, other_key, algorithm="RS256", headers={"kid": "k1"})
        assert (await client.post(f"{API}/auth/apple", json={"identity_token": forged, **consent})).status_code == 401
        assert (await client.post(f"{API}/auth/apple", json={"identity_token": "not-a-jwt", **consent})).status_code == 401
    finally:
        security.set_apple_keys_override(None)


async def test_preferences_roundtrip(client, auth):
    resp = await client.patch(f"{API}/users/preferences", headers=auth, json={"budget_max": 150000, "preferred_brands": ["샘플전자", " "], "priorities": ["price"]})
    assert resp.status_code == 200
    body = (await client.get(f"{API}/users/preferences", headers=auth)).json()
    assert body["preferred_brands"] == ["샘플전자"] and float(body["budget_max"]) == 150000 and body["personalization_enabled"] is True


async def test_delete_account_removes_personal_data(client, db):
    headers = await signup(client)
    auth = {"Authorization": headers["Authorization"]}
    products = await search_ids(client)
    await client.get(f"{API}/products/search", params={"q": "로봇청소기"}, headers=auth)
    assert (await client.post(f"{API}/wishlists", headers=auth, json={"product_id": products[0]["id"]})).status_code == 201
    assert (await client.post(f"{API}/ai/conversations", headers=auth, json={"message": "무선 이어폰 추천해 줘"})).status_code == 201
    assert (await client.delete(f"{API}/users/me", headers=auth)).status_code == 204
    uid = int(headers["_id"])
    assert await db.get(User, uid) is None
    for model in (Wishlist, AIConversation, Search):
        assert await db.scalar(select(func.count()).select_from(model).where(model.user_id == uid)) == 0
    assert (await client.get(f"{API}/users/me", headers=auth)).status_code == 401
    assert (await client.post(f"{API}/auth/refresh", json={"refresh_token": headers["_refresh"]})).status_code == 401


async def test_auth_rate_limit(client):
    codes = []
    for _ in range(12):
        resp = await client.post(f"{API}/auth/email", json={"mode": "login", "email": "nobody@example.com", "password": "password-1234"})
        codes.append(resp.status_code)
    assert codes[:10] == [401] * 10 and codes[10] == 429 and codes[11] == 429


async def test_signup_accepts_ios_consent_field_name(client):
    """iOS 앱은 confirmAge14 를 confirm_age14 로 보낸다. 이 이름으로도 가입돼야 한다."""
    resp = await client.post("/api/v1/auth/email", json={
        "mode": "signup", "email": "ios@example.com", "password": "password-1234",
        "agree_terms": True, "agree_privacy": True, "confirm_age14": True})
    assert resp.status_code == 200, resp.text
