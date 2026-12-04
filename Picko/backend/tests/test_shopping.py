from sqlalchemy import func, select

from app import deps, worker
from app.models import NotificationToken, PriceHistory, Provider, SystemSetting
from app.providers.mock import MockProvider
from tests.conftest import search_ids, signup

API = "/api/v1"


async def test_comparison_dynamic_rows_and_limits(client):
    products = await search_ids(client)
    ids = [p["id"] for p in products]
    resp = await client.post(f"{API}/comparisons", json={"product_ids": ids[:3]})
    assert resp.status_code == 201, resp.text
    body = resp.json()
    labels = {r["key"]: r for r in body["rows"]}
    assert len(body["products"]) == 3 and all(len(r["values"]) == 3 for r in body["rows"])
    assert labels["price"]["values"][0] == "59,000원" and labels["reviews"]["values"] == [None, None, None]
    assert body["analysis"]["cheapest_product_id"] == ids[0] and body["analysis"]["source"] == "rules"
    assert any("리뷰" in n for n in body["analysis"]["notes"])
    assert (await client.post(f"{API}/comparisons", json={"product_ids": ids[:1]})).status_code == 422
    assert (await client.post(f"{API}/comparisons", json={"product_ids": [ids[0], ids[0]]})).status_code == 422
    assert (await client.post(f"{API}/comparisons", json={"product_ids": [1, 2, 3, 4, 5]})).status_code == 422
    assert (await client.post(f"{API}/comparisons", json={"product_ids": [ids[0], 999999]})).status_code == 404
    # 다른 카테고리끼리는 공통 항목만
    shirt = (await search_ids(client, "셔츠"))[0]["id"]
    mixed = (await client.post(f"{API}/comparisons", json={"product_ids": [ids[0], shirt]})).json()
    assert any("카테고리가 서로 달라" in n for n in mixed["analysis"]["notes"])
    assert (await client.get(f"{API}/comparisons/{body['id']}", headers={"X-Device-Id": "other-device-1234"})).status_code == 404
    assert (await client.delete(f"{API}/comparisons/{body['id']}")).status_code == 204
    assert (await client.get(f"{API}/comparisons/{body['id']}")).status_code == 404


async def test_comparison_category_attributes_from_title(client, db):
    from app.models import Product
    products = await search_ids(client, "로봇청소기")
    first = await db.get(Product, products[0]["id"])
    first.canonical_name += " 5200mAh 3.5kg"
    await db.commit()
    body = (await client.post(f"{API}/comparisons", json={"product_ids": [p["id"] for p in products[:2]]})).json()
    rows = {r["key"]: r["values"] for r in body["rows"]}
    assert rows["weight"][0] == "3.5kg (상품명 기준)" and rows["weight"][1] is None
    assert "storage" not in rows  # 가전 카테고리에는 저장 용량 속성이 없다


async def test_wishlist_crud_and_isolation(client):
    products = await search_ids(client)
    a = await signup(client, "a@example.com")
    b = await signup(client, "b@example.com")
    ha, hb = {"Authorization": a["Authorization"]}, {"Authorization": b["Authorization"]}
    assert (await client.post(f"{API}/wishlists", json={"product_id": products[0]["id"]})).status_code == 401
    first = await client.post(f"{API}/wishlists", headers=ha, json={"product_id": products[0]["id"]})
    again = await client.post(f"{API}/wishlists", headers=ha, json={"product_id": products[0]["id"]})
    assert first.status_code == 201 and again.json()["id"] == first.json()["id"]  # 멱등
    assert float(first.json()["price_when_added"]) == 59000 and float(first.json()["price_change"]) == 0
    assert len((await client.get(f"{API}/wishlists", headers=ha)).json()) == 1
    assert (await client.get(f"{API}/wishlists", headers=hb)).json() == []
    assert (await client.delete(f"{API}/wishlists/{first.json()['id']}", headers=hb)).status_code == 404  # 남의 것 삭제 불가
    assert (await client.delete(f"{API}/wishlists/{first.json()['id']}", headers=ha)).status_code == 204
    assert (await client.get(f"{API}/wishlists", headers=ha)).json() == []
    assert (await client.post(f"{API}/wishlists", headers=ha, json={"product_id": 999999})).status_code == 404


async def test_price_alert_triggers_on_real_price_drop(client, auth, db):
    product = next(p for p in await search_ids(client) if p["model_number"] == "DS-NC7")
    created = await client.post(f"{API}/price-alerts", headers=auth, json={"product_id": product["id"], "target_price": 100000})
    assert created.status_code == 201 and created.json()["status"] == "watching" and float(created.json()["last_price"]) == 129000
    db.add(NotificationToken(user_id=1 + 1, token="a" * 64, environment="sandbox"))
    await db.commit()
    stats = await worker.run_price_check(db)
    assert stats["checked"] == 1 and stats["triggered"] == 0  # 가격이 그대로면 알리지 않는다
    assert (await client.get(f"{API}/price-alerts", headers=auth)).json()[0]["status"] == "watching"
    MockProvider.price_overrides = {"m-1003": 95000}
    stats = await worker.run_price_check(db)
    assert stats["triggered"] == 1 and stats["pushed"] == 0  # APNs 키가 없으면 푸시는 보내지 않고 앱 안에서만 표시
    alert = (await client.get(f"{API}/price-alerts", headers=auth)).json()[0]
    assert alert["status"] == "triggered" and float(alert["last_price"]) == 95000 and alert["triggered_at"]
    history = (await client.get(f"{API}/products/{product['id']}/price-history")).json()
    assert [float(h["price"]) for h in history] == [95000]  # 하루 최저가 1건
    assert await db.scalar(select(func.count()).select_from(PriceHistory)) >= 2
    wish = (await client.get(f"{API}/wishlists", headers=auth)).json()
    assert float(wish[0]["price_change"]) == -34000 and wish[0]["alert"]["status"] == "triggered"
    patched = await client.patch(f"{API}/price-alerts/{alert['id']}", headers=auth, json={"target_price": 90000})
    assert patched.json()["status"] == "watching"
    assert (await client.post(f"{API}/price-alerts", headers=auth, json={"product_id": product["id"], "target_price": 0})).status_code == 422


async def test_price_alert_unsupported_when_provider_forbids_tracking(client, auth, db):
    provider = await db.scalar(select(Provider).where(Provider.code == "mock"))
    provider.data_policy = {**provider.data_policy, "price_tracking": False, "price_history": False}
    await db.commit()
    product = (await search_ids(client))[0]
    assert product["price_tracking_supported"] is False
    created = await client.post(f"{API}/price-alerts", headers=auth, json={"product_id": product["id"], "target_price": 10000})
    assert created.json()["status"] == "unsupported"
    MockProvider.price_overrides = {"m-1001": 5000, "m-1002": 5000}
    stats = await worker.run_price_check(db)
    assert stats == {"checked": 0, "triggered": 0, "pushed": 0, "skipped_unsupported": 1, "errors": 0}
    assert await db.scalar(select(func.count()).select_from(PriceHistory)) == 0  # 허용되지 않으면 이력을 쌓지 않는다
    assert (await client.get(f"{API}/products/{product['id']}/price-history")).json() == []


async def test_alert_isolation_and_billing_gate(client, db):
    product = (await search_ids(client))[0]
    a = {"Authorization": (await signup(client, "a@example.com"))["Authorization"]}
    b = {"Authorization": (await signup(client, "b@example.com"))["Authorization"]}
    alert = (await client.post(f"{API}/price-alerts", headers=a, json={"product_id": product["id"], "target_price": 50000})).json()
    assert (await client.patch(f"{API}/price-alerts/{alert['id']}", headers=b, json={"is_active": False})).status_code == 404
    assert (await client.delete(f"{API}/price-alerts/{alert['id']}", headers=b)).status_code == 404
    db.add(SystemSetting(key="billing", value={"enforced": True}))
    await db.commit()
    deps.clear_settings_cache()  # DB 를 직접 고쳤으니 서버가 기억해 둔 설정을 비운다
    gated = await client.post(f"{API}/price-alerts", headers=b, json={"product_id": product["id"], "target_price": 50000})
    assert gated.status_code == 403  # 결제 정책이 켜지면 FREE 는 가격 알림 불가


async def test_admin_is_restricted_and_audited(client, auth, admin_auth):
    for path in ("/admin/dashboard", "/admin/users", "/admin/providers", "/admin/searches", "/admin/settings", "/admin/logs"):
        assert (await client.get(f"{API}{path}", headers=auth)).status_code == 403
        assert (await client.get(f"{API}{path}", headers=admin_auth)).status_code == 200, path
    dash = (await client.get(f"{API}/admin/dashboard", headers=admin_auth)).json()
    assert dash["users"]["total"] == 2 and dash["system"]["llm"] == "not_configured"
    plan = await client.patch(f"{API}/admin/plans/plus", headers=admin_auth, json={"price_krw": 5900})
    assert plan.json()["price_krw"] == 5900
    assert next(p for p in (await client.get(f"{API}/plans")).json() if p["code"] == "plus")["price_krw"] == 5900
    assert (await client.put(f"{API}/admin/settings/limits", headers=admin_auth, json={"guest_daily_ai_searches": 3})).json()["guest_daily_ai_searches"] == 3
    assert (await client.put(f"{API}/admin/settings/limits", headers=admin_auth, json={"nope": 1})).status_code == 422
    users = (await client.get(f"{API}/admin/users", headers=admin_auth)).json()
    me = next(u for u in users if u["is_admin"])
    assert (await client.patch(f"{API}/admin/users/{me['id']}", headers=admin_auth, json={"is_admin": False})).status_code == 409
    other = next(u for u in users if not u["is_admin"])
    await client.patch(f"{API}/admin/users/{other['id']}", headers=admin_auth, json={"is_active": False})
    assert (await client.get(f"{API}/users/me", headers=auth)).status_code == 401  # 정지된 계정
    providers = (await client.get(f"{API}/admin/providers", headers=admin_auth)).json()
    coupang = next(p for p in providers if p["code"] == "coupang_partners")
    health = (await client.post(f"{API}/admin/providers/{coupang['id']}/health", headers=admin_auth)).json()
    assert health["last_health_status"] == "not_configured"
    actions = [log["action"] for log in (await client.get(f"{API}/admin/logs", headers=admin_auth)).json()]
    assert {"plan.update", "setting.update", "user.update"} <= set(actions)
    assert (await client.get("/admin")).status_code == 200  # 페이지 자체는 정적 파일, 데이터는 모두 토큰 필요


async def test_openapi_and_error_shape(client):
    spec = (await client.get("/openapi.json")).json()
    for path in ["/api/v1/auth/apple", "/api/v1/auth/email", "/api/v1/auth/refresh", "/api/v1/auth/logout", "/api/v1/users/me",
                 "/api/v1/users/preferences", "/api/v1/categories", "/api/v1/categories/{category_id}", "/api/v1/categories/{category_id}/products",
                 "/api/v1/products/search", "/api/v1/products/{product_id}", "/api/v1/products/{product_id}/offers", "/api/v1/offers/{offer_id}",
                 "/api/v1/ai/search", "/api/v1/ai/conversations", "/api/v1/ai/conversations/{conversation_id}",
                 "/api/v1/ai/conversations/{conversation_id}/messages", "/api/v1/comparisons", "/api/v1/comparisons/{comparison_id}",
                 "/api/v1/wishlists", "/api/v1/wishlists/{wishlist_id}", "/api/v1/price-alerts", "/api/v1/price-alerts/{alert_id}",
                 "/api/v1/offers/{offer_id}/click", "/api/v1/webhooks/affiliate/{provider}"]:
        assert path in spec["paths"], path
    missing = await client.get(f"{API}/nope")
    assert missing.status_code == 404 and set(missing.json()["error"]) == {"code", "message"}
    invalid = await client.post(f"{API}/ai/search", json={"query": ""})
    assert invalid.status_code == 422 and invalid.json()["error"]["code"] == "validation_error"
