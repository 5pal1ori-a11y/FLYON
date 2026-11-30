// 스쿨데이 NEIS 프록시 (Cloudflare Workers)
//
// 앱에는 NEIS 인증키를 넣지 않고, 이 프록시가 키를 붙여 NEIS로 전달한다.
//   앱  →  https://<worker 주소>/hub/mealServiceDietInfo?...  →  open.neis.go.kr
//
// 배포:
//   Cloudflare API 또는 wrangler 로 배포. KV 네임스페이스 "schoolday-neis-config" 를 CONFIG 로 연결한다.
//   인증키는 코드·저장소에 적지 않는다. KV(CONFIG)의 NEIS_KEY 항목, 또는 비밀 변수 NEIS_KEY 에 둔다.
// 배포 후 앱의 NEIS_BASE_URL 을 https://<worker 주소>/hub 로 바꾼다.

const NEIS = "https://open.neis.go.kr/hub";

// 앱이 실제로 쓰는 서비스와 파라미터만 통과시킨다.
const SERVICES = {
  schoolInfo: { ttl: 86400, params: ["SCHUL_NM", "ATPT_OFCDC_SC_CODE", "SCHUL_KND_SC_NM"] },
  classInfo: { ttl: 86400, params: ["ATPT_OFCDC_SC_CODE", "SD_SCHUL_CODE", "AY", "GRADE"] },
  mealServiceDietInfo: { ttl: 3600, params: ["ATPT_OFCDC_SC_CODE", "SD_SCHUL_CODE", "MLSV_FROM_YMD", "MLSV_TO_YMD"] },
  SchoolSchedule: { ttl: 21600, params: ["ATPT_OFCDC_SC_CODE", "SD_SCHUL_CODE", "AA_FROM_YMD", "AA_TO_YMD"] },
};
const TIMETABLE = { ttl: 1800, params: ["ATPT_OFCDC_SC_CODE", "SD_SCHUL_CODE", "GRADE", "CLASS_NM", "TI_FROM_YMD", "TI_TO_YMD"] };
SERVICES.elsTimetable = TIMETABLE;
SERVICES.misTimetable = TIMETABLE;
SERVICES.hisTimetable = TIMETABLE;

function json(body, status = 200, extra = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...extra },
  });
}

// 인증키는 비밀 변수 NEIS_KEY, 없으면 KV(CONFIG)에 저장된 값을 쓴다.
let memo = { key: "", at: 0 };
async function readKey(env) {
  if (env.NEIS_KEY) return env.NEIS_KEY;
  if (!env.CONFIG) return "";
  if (Date.now() - memo.at < 60000) return memo.key;
  memo = { key: (await env.CONFIG.get("NEIS_KEY")) || "", at: Date.now() };
  return memo.key;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
    const service = url.pathname.replace(/^\/hub\//, "").replace(/^\//, "");
    const rule = SERVICES[service];
    if (!rule) return json({ error: "not_found" }, 404);

    // 허용한 파라미터만 골라 NEIS 요청을 새로 만든다. (KEY, pSize 등은 클라이언트가 바꿀 수 없다)
    const upstream = new URL(`${NEIS}/${service}`);
    upstream.searchParams.set("Type", "json");
    upstream.searchParams.set("pIndex", "1");
    upstream.searchParams.set("pSize", "1000");
    for (const name of rule.params) {
      const value = url.searchParams.get(name);
      if (value && value.length <= 60) upstream.searchParams.set(name, value);
    }

    // 인증키(NEIS_KEY)가 아직 등록되지 않았으면 키 없는 샘플 호출(요청당 5건)로 그대로 전달한다.
    // 이때는 캐시하지 않아, 키를 등록하는 즉시 전체 데이터가 내려간다.
    const neisKey = await readKey(env);
    const hasKey = Boolean(neisKey);

    // 캐시 키에는 인증키가 들어가지 않도록 KEY를 붙이기 전 주소를 쓴다.
    const cacheKey = new Request(upstream.toString());
    const cache = caches.default;
    if (hasKey) {
      const cached = await cache.match(cacheKey);
      if (cached) return cached;
      upstream.searchParams.set("KEY", neisKey);
    }
    let response;
    try {
      response = await fetch(upstream.toString(), { cf: { cacheTtl: 0 } });
    } catch {
      return json({ error: "upstream_unreachable" }, 502);
    }
    if (!response.ok) return json({ error: "upstream_error", status: response.status }, 502);

    const body = await response.text();
    // NEIS는 키가 틀려도 200으로 오류 본문(ERROR-…)을 준다. 정상 응답만 캐시한다.
    const cacheable = hasKey && !body.includes('"ERROR-');
    const result = new Response(body, {
      headers: {
        "content-type": "application/json; charset=utf-8",
        "cache-control": cacheable ? `public, max-age=${rule.ttl}` : "no-store",
      },
    });
    if (cacheable) ctx.waitUntil(cache.put(cacheKey, result.clone()));
    return result;
  },
};
