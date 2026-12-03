"""Redis 캐시/카운터. REDIS_URL 이 없거나 연결에 실패하면 프로세스 내 메모리로 대체한다."""
import logging
import pickle
import time

import redis.asyncio as aioredis

from .config import get_settings

log = logging.getLogger("picko.cache")
_redis: aioredis.Redis | None = None
_redis_failed = False
_memory: dict[str, tuple[float, bytes]] = {}


async def _client() -> aioredis.Redis | None:
    global _redis, _redis_failed
    url = get_settings().redis_url
    if not url or _redis_failed:
        return None
    if _redis is None:
        try:
            _redis = aioredis.from_url(url, socket_connect_timeout=1, socket_timeout=1)
            await _redis.ping()
        except Exception:
            log.warning("Redis 연결 실패 — 메모리 캐시로 동작합니다.")
            _redis, _redis_failed = None, True
    return _redis


def _mem_get(key: str) -> bytes | None:
    item = _memory.get(key)
    if not item:
        return None
    if item[0] < time.time():
        _memory.pop(key, None)
        return None
    return item[1]


async def get_pickle(key: str):
    r = await _client()
    try:
        data = await r.get(key) if r else _mem_get(key)
    except Exception:
        data = _mem_get(key)
    return pickle.loads(data) if data else None


async def set_pickle(key: str, value, ttl: int) -> None:
    data = pickle.dumps(value)
    r = await _client()
    try:
        if r:
            await r.set(key, data, ex=ttl)
            return
    except Exception:
        pass
    if len(_memory) > 2000:
        _memory.clear()
    _memory[key] = (time.time() + ttl, data)


async def incr_window(key: str, window_seconds: int) -> int:
    """고정 윈도 카운터(레이트 리밋용). 현재 윈도의 누적 횟수를 돌려준다."""
    bucket = f"rl:{key}:{int(time.time() // window_seconds)}"
    r = await _client()
    try:
        if r:
            count = await r.incr(bucket)
            if count == 1:
                await r.expire(bucket, window_seconds + 1)
            return int(count)
    except Exception:
        pass
    item = _memory.get(bucket)
    count = (pickle.loads(item[1]) if item and item[0] > time.time() else 0) + 1
    _memory[bucket] = (time.time() + window_seconds + 1, pickle.dumps(count))
    return count


async def clear() -> None:
    _memory.clear()
    r = await _client()
    if r:
        try:
            await r.flushdb()
        except Exception:
            pass


async def close() -> None:
    global _redis, _redis_failed
    if _redis is not None:
        await _redis.aclose()
    _redis, _redis_failed = None, False
