"""APNs 푸시(토큰 기반 인증). 키가 없으면 보내지 않고 False 를 돌려준다."""
import logging
import time

import httpx
import jwt

from .config import get_settings

log = logging.getLogger("picko.push")
_token: tuple[float, str] | None = None


def configured() -> bool:
    s = get_settings()
    return bool(s.apns_key_id and s.apns_team_id and s.apns_private_key)


def _provider_token() -> str:
    global _token
    if _token and _token[0] > time.time():
        return _token[1]
    s = get_settings()
    token = jwt.encode({"iss": s.apns_team_id, "iat": int(time.time())}, s.apns_private_key.replace("\\n", "\n"),
                       algorithm="ES256", headers={"kid": s.apns_key_id})
    _token = (time.time() + 3000, token)  # APNs 토큰은 60분 유효 → 50분마다 갱신
    return token


async def send(device_token: str, *, title: str, body: str, data: dict | None = None, sandbox: bool | None = None) -> str:
    """'sent' | 'not_configured' | 'invalid_token' | 'failed'"""
    if not configured():
        return "not_configured"
    s = get_settings()
    use_sandbox = s.apns_use_sandbox if sandbox is None else sandbox
    host = "api.sandbox.push.apple.com" if use_sandbox else "api.push.apple.com"
    payload = {"aps": {"alert": {"title": title, "body": body}, "sound": "default"}, **(data or {})}
    headers = {"authorization": f"bearer {_provider_token()}", "apns-topic": s.apple_bundle_id, "apns-push-type": "alert"}
    try:
        async with httpx.AsyncClient(http2=True, timeout=10.0) as client:
            resp = await client.post(f"https://{host}/3/device/{device_token}", json=payload, headers=headers)
    except httpx.HTTPError as exc:
        log.warning("APNs 전송 실패: %s", exc.__class__.__name__)
        return "failed"
    if resp.status_code == 200:
        return "sent"
    if resp.status_code in (400, 410):
        return "invalid_token"
    log.warning("APNs 응답 %s", resp.status_code)
    return "failed"
