import os

os.environ.update({
    "ENVIRONMENT": "test", "DATABASE_URL": os.environ.get("TEST_DATABASE_URL", "postgresql+asyncpg://picko:picko@localhost:5432/picko_test"),
    "REDIS_URL": "", "JWT_SECRET": "test-secret-test-secret-test-secret-123", "ENABLE_MOCK_PROVIDER": "true",
    "LLM_PROVIDER": "none", "ANTHROPIC_API_KEY": "", "COUPANG_ACCESS_KEY": "", "COUPANG_SECRET_KEY": "",
    "ADMIN_EMAIL": "admin@example.com", "ADMIN_PASSWORD": "admin-pass-1234", "APNS_KEY_ID": "",
})

import httpx
import pytest
from sqlalchemy import text

from app import cache, deps, seed
from app.ai import llm as llm_module
from app.db import get_engine, session_factory
from app.main import app
from app.models import Base
from app.providers import registry
from app.providers.mock import MockProvider

DEVICE = {"X-Device-Id": "test-device-0001"}


@pytest.fixture(scope="session", autouse=True)
async def _schema():
    async with get_engine().begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
    yield


@pytest.fixture(autouse=True)
async def _clean():
    async with get_engine().begin() as conn:
        tables = ", ".join(f'"{t.name}"' for t in Base.metadata.sorted_tables)
        await conn.execute(text(f"TRUNCATE {tables} RESTART IDENTITY CASCADE"))
    await cache.clear()
    deps.clear_settings_cache()
    registry.reset_adapters()
    MockProvider.price_overrides = {}
    llm_module.set_llm_override(None)
    async with session_factory()() as db:
        await seed.run(db)
        await registry.sync_provider_rows(db)
    yield


@pytest.fixture
async def db():
    async with session_factory()() as session:
        yield session


@pytest.fixture
async def client():
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test", headers=DEVICE) as c:
        yield c


async def signup(client, email="user@example.com", password="password-1234") -> dict:
    resp = await client.post("/api/v1/auth/email", json={
        "mode": "signup", "email": email, "password": password, "agree_terms": True, "agree_privacy": True, "confirm_age_14": True})
    assert resp.status_code == 200, resp.text
    data = resp.json()
    return {"Authorization": f"Bearer {data['access_token']}", "_refresh": data["refresh_token"], "_id": str(data["user"]["id"])}


@pytest.fixture
async def auth(client) -> dict:
    headers = await signup(client)
    return {"Authorization": headers["Authorization"]}


@pytest.fixture
async def admin_auth(client) -> dict:
    resp = await client.post("/api/v1/auth/email", json={"mode": "login", "email": "admin@example.com", "password": "admin-pass-1234"})
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}


async def search_ids(client, q="무선 이어폰") -> list[dict]:
    resp = await client.get("/api/v1/products/search", params={"q": q})
    assert resp.status_code == 200, resp.text
    return resp.json()["products"]
