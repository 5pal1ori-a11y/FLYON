// 오늘맵: 지하철·버스 실시간 도착 정보 (공공 API 중계)
//   GET /oneulmap-transit/subway?station=강남
//   GET /oneulmap-transit/bus/stops?lat=37.49&lon=127.02
//   GET /oneulmap-transit/bus/arrivals?city=31010&stop=GGB201000001
// 필요한 시크릿: SEOUL_SUBWAY_API_KEY (지하철), DATA_GO_KR_KEY (버스). 없으면 해당 경로가 503.
// 인증키를 앱에 넣지 않으려고 서버에서 호출한다. 같은 요청은 잠깐 캐시해 하루 호출 한도를 아낀다.
// 응답에는 항상 출처(source)와 받아 온 시각(fetched_at)을 넣는다.

const json = (body: unknown, status = 200) =>
  Response.json(body, { status, headers: { "cache-control": "no-store" } });

type Cached = { at: number; body: unknown };
const cache = new Map<string, Cached>();
const CACHE_LIMIT = 500;

async function cached(key: string, ttlMs: number, load: () => Promise<unknown>): Promise<unknown> {
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < ttlMs) return hit.body;
  const body = await load();
  if (cache.size >= CACHE_LIMIT) cache.clear();
  cache.set(key, { at: Date.now(), body });
  return body;
}

class ProviderError extends Error {
  status: number;
  constructor(message: string, status = 502) {
    super(message);
    this.status = status;
  }
}

// ---------- 지하철 (서울 열린데이터광장 실시간 도착정보) ----------

const SUBWAY_LINES: Record<string, string> = {
  "1001": "1호선", "1002": "2호선", "1003": "3호선", "1004": "4호선", "1005": "5호선",
  "1006": "6호선", "1007": "7호선", "1008": "8호선", "1009": "9호선",
  "1032": "GTX-A", "1063": "경의중앙선", "1065": "공항철도", "1067": "경춘선",
  "1075": "수인분당선", "1077": "신분당선", "1081": "경강선", "1092": "우이신설선",
  "1093": "서해선", "1094": "신림선",
};

const STATION = /^[가-힣A-Za-z0-9().·\- ]{1,20}$/;

/// "2026-12-05 10:42:11" (한국 시각) -> epoch ms
function parseKst(text: unknown): number | null {
  if (typeof text !== "string") return null;
  const m = text.match(/^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})/);
  if (!m) return null;
  const ms = Date.parse(`${m[1]}-${m[2]}-${m[3]}T${m[4]}:${m[5]}:${m[6]}+09:00`);
  return Number.isFinite(ms) ? ms : null;
}

async function subwayArrivals(station: string, key: string) {
  const url = `http://swopenapi.seoul.go.kr/api/subway/${encodeURIComponent(key)}/json/realtimeStationArrival/0/40/${
    encodeURIComponent(station)
  }`;
  const res = await fetch(url);
  if (!res.ok) throw new ProviderError(`seoul subway http ${res.status}`);
  const body = await res.json().catch(() => null);
  if (!body) throw new ProviderError("seoul subway: unreadable response");

  const fetchedAt = new Date();
  const rows: Array<Record<string, unknown>> = Array.isArray(body.realtimeArrivalList) ? body.realtimeArrivalList : [];
  if (rows.length === 0) {
    // 데이터 없음(INFO-200)은 오류가 아니라 빈 목록이다.
    const code = String(body.code ?? body.errorMessage?.code ?? "");
    if (code && code !== "INFO-000" && code !== "INFO-200") {
      throw new ProviderError(`seoul subway: ${code}`);
    }
  }

  const items = rows.map((r) => {
    const generated = parseKst(r.recptnDt);
    const raw = Number(r.barvlDt);
    // 생성 시각 이후 흐른 시간만큼 남은 시간을 줄인다. 0은 "남은 시간 없음"이 아니라 값이 없다는 뜻이다.
    let seconds: number | null = null;
    if (Number.isFinite(raw) && raw > 0) {
      const elapsed = generated ? Math.max(0, (fetchedAt.getTime() - generated) / 1000) : 0;
      seconds = Math.max(0, Math.round(raw - elapsed));
    }
    const id = String(r.subwayId ?? "");
    return {
      line: SUBWAY_LINES[id] ?? id,
      direction: String(r.updnLine ?? ""),
      heading: String(r.trainLineNm ?? ""),
      destination: String(r.bstatnNm ?? ""),
      message: String(r.arvlMsg2 ?? ""),
      position: String(r.arvlMsg3 ?? ""),
      seconds,
      express: String(r.btrainSttus ?? "") !== "" && String(r.btrainSttus) !== "일반",
      last_train: String(r.lstcarAt ?? "0") === "1",
      generated_at: generated ? new Date(generated).toISOString() : null,
    };
  });

  return {
    source: "서울 열린데이터광장",
    realtime: true,
    fetched_at: fetchedAt.toISOString(),
    station,
    items,
  };
}

// ---------- 버스 (국토교통부 TAGO) ----------

const TAGO = "https://apis.data.go.kr/1613000";

async function tagoItems(path: string, key: string, params: Record<string, string>) {
  const url = new URL(`${TAGO}/${path}`);
  for (const [k, v] of Object.entries(params)) url.searchParams.set(k, v);
  url.searchParams.set("_type", "json");
  url.searchParams.set("numOfRows", "50");
  url.searchParams.set("pageNo", "1");
  // 인증키는 이미 인코딩된 값일 수 있어 그대로 붙인다.
  const address = `${url.toString()}&serviceKey=${key.includes("%") ? key : encodeURIComponent(key)}`;
  const res = await fetch(address);
  const text = await res.text();
  if (!res.ok) throw new ProviderError(`tago http ${res.status}`);
  let root: any;
  try {
    root = JSON.parse(text);
  } catch {
    // 인증 오류는 _type=json이어도 XML로 온다.
    if (text.includes("SERVICE_KEY") || text.includes("SERVICE KEY")) throw new ProviderError("tago: service key not registered", 503);
    if (text.includes("LIMITED_NUMBER")) throw new ProviderError("tago: daily limit exceeded", 429);
    throw new ProviderError("tago: unreadable response");
  }
  const code = String(root?.response?.header?.resultCode ?? "");
  if (code && code !== "00") throw new ProviderError(`tago: ${code}`);
  const item = root?.response?.body?.items?.item;
  if (Array.isArray(item)) return item as Array<Record<string, unknown>>;
  if (item && typeof item === "object") return [item as Record<string, unknown>];
  return [];
}

async function busStops(lat: number, lon: number, key: string) {
  const rows = await tagoItems("BusSttnInfoInqireService/getCrdntPrxmtSttnList", key, {
    gpsLati: lat.toFixed(5),
    gpsLong: lon.toFixed(5),
  });
  return {
    source: "국토교통부 TAGO",
    realtime: false,
    fetched_at: new Date().toISOString(),
    items: rows
      .map((r) => ({
        city: String(r.citycode ?? ""),
        id: String(r.nodeid ?? ""),
        name: String(r.nodenm ?? ""),
        number: r.nodeno == null ? "" : String(r.nodeno),
        latitude: Number(r.gpslati),
        longitude: Number(r.gpslong),
      }))
      .filter((s) => s.city && s.id && Number.isFinite(s.latitude) && Number.isFinite(s.longitude)),
  };
}

async function busArrivals(city: string, stop: string, key: string) {
  const rows = await tagoItems("ArvlInfoInqireService/getSttnAcctoArvlPrearngeInfoList", key, {
    cityCode: city,
    nodeId: stop,
  });
  return {
    source: "국토교통부 TAGO",
    realtime: true,
    fetched_at: new Date().toISOString(),
    items: rows
      .map((r) => ({
        route: String(r.routeno ?? ""),
        route_type: String(r.routetp ?? ""),
        seconds: Number.isFinite(Number(r.arrtime)) ? Number(r.arrtime) : null,
        stops_away: Number.isFinite(Number(r.arrprevstationcnt)) ? Number(r.arrprevstationcnt) : null,
        low_floor: String(r.vehicletp ?? "").includes("저상"),
      }))
      .filter((a) => a.route)
      .sort((a, b) => (a.seconds ?? Infinity) - (b.seconds ?? Infinity)),
  };
}

// ---------- 라우팅 ----------

Deno.serve(async (req) => {
  if (req.method !== "GET") return new Response("method not allowed", { status: 405 });
  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/oneulmap-transit/, "").replace(/\/+$/, "");

  try {
    if (path === "/status") {
      return json({
        subway: Boolean(Deno.env.get("SEOUL_SUBWAY_API_KEY")),
        bus: Boolean(Deno.env.get("DATA_GO_KR_KEY")),
      });
    }

    if (path === "/subway") {
      const station = (url.searchParams.get("station") ?? "").trim();
      if (!STATION.test(station)) return json({ error: "invalid request" }, 400);
      const key = Deno.env.get("SEOUL_SUBWAY_API_KEY");
      if (!key) return json({ error: "subway not configured" }, 503);
      return json(await cached(`subway:${station}`, 15_000, () => subwayArrivals(station, key)));
    }

    if (path === "/bus/stops") {
      const lat = Number(url.searchParams.get("lat"));
      const lon = Number(url.searchParams.get("lon"));
      // 한국 범위 밖 좌표는 받지 않는다.
      if (!(lat >= 33 && lat <= 39) || !(lon >= 124 && lon <= 132)) return json({ error: "invalid request" }, 400);
      const key = Deno.env.get("DATA_GO_KR_KEY");
      if (!key) return json({ error: "bus not configured" }, 503);
      // 약 100m 격자로 묶어 캐시한다. 정류장 위치는 자주 바뀌지 않는다.
      const cell = `${lat.toFixed(3)},${lon.toFixed(3)}`;
      return json(await cached(`stops:${cell}`, 10 * 60_000, () => busStops(lat, lon, key)));
    }

    if (path === "/bus/arrivals") {
      const city = url.searchParams.get("city") ?? "";
      const stop = url.searchParams.get("stop") ?? "";
      if (!/^\d{1,8}$/.test(city) || !/^[A-Za-z0-9]{1,30}$/.test(stop)) return json({ error: "invalid request" }, 400);
      const key = Deno.env.get("DATA_GO_KR_KEY");
      if (!key) return json({ error: "bus not configured" }, 503);
      return json(await cached(`arrivals:${city}:${stop}`, 20_000, () => busArrivals(city, stop, key)));
    }

    return json({ error: "not found" }, 404);
  } catch (error) {
    if (error instanceof ProviderError) {
      console.error("oneulmap-transit", error.message);
      return json({ error: "provider error", detail: error.message }, error.status);
    }
    console.error("oneulmap-transit", String(error).slice(0, 200));
    return json({ error: "internal error" }, 500);
  }
});
