// Next AI 서버 (Cloudflare Workers + Workers AI)
//
// 앱에는 AI 키를 넣지 않는다. 앱은 이 Worker 만 호출한다.
//   GET  /health        상태 확인
//   GET  /v1/limits     사용 한도와 오늘 남은 횟수 (헤더 x-device-id)
//   POST /v1/agent      에이전트 실행 (SSE 스트림: plan, step, device_tools, answer, error, usage, done)
//   POST /v1/extract    DOCX·XLSX 에서 글자 추출 (본문: 파일 바이트, 헤더 x-file-name)
//
// 서버는 대화·파일·기억을 저장하지 않는다. 저장하는 것은 하루 사용 횟수뿐이다
// (날짜 + 기기 식별자의 SHA-256 해시 + 횟수, schema.sql).
// 바인딩: AI (Workers AI), DB (D1: nextai-db), LIMITER (IP 당 분당 요청 수, 선택)

import { runAgent, LIMITS } from "./agent.js";
import { makeProvider, bindingRunner } from "./provider.js";
import { extractDocument, ExtractError } from "./extract.js";

const FREE_DAILY_TASKS = 30;       // 기기 하나가 하루에 시작할 수 있는 작업 수
const GLOBAL_DAILY_TASKS = 3000;   // 서비스 전체 하루 상한 (비용 보호)
const MAX_AGENT_BODY = 1500000;
const MAX_EXTRACT_BODY = 8 * 1024 * 1024;

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });
}

const fail = (status, code, message) => json({ error: { code, message } }, status);

function seoulDay(now = new Date()) {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Seoul", year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
}

async function deviceHash(deviceId) {
  if (typeof deviceId !== "string" || !/^[0-9a-fA-F-]{32,40}$/.test(deviceId)) return null;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode("nextai:" + deviceId.toLowerCase()));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function usedToday(env, device, day) {
  if (!env.DB) return 0;
  const row = await env.DB.prepare("SELECT count FROM usage WHERE day = ?1 AND device = ?2").bind(day, device).first();
  return row ? row.count : 0;
}

// 작업 하나를 시작할 수 있으면 횟수를 올리고 남은 횟수를 돌려준다. 한도를 넘으면 null 사유.
async function consume(env, device) {
  if (!env.DB) return { ok: true, remaining: null };
  const day = seoulDay();
  const [mine, all] = await Promise.all([usedToday(env, device, day), usedToday(env, "*", day)]);
  if (all >= GLOBAL_DAILY_TASKS) return { ok: false, code: "service_busy", message: "오늘 서비스 전체 사용량이 가득 찼습니다. 내일 다시 이용해 주세요." };
  if (mine >= FREE_DAILY_TASKS) return { ok: false, code: "daily_limit", message: `오늘 사용할 수 있는 ${FREE_DAILY_TASKS}회를 모두 썼습니다. 자정(한국 시각)에 다시 채워집니다.` };
  const upsert = "INSERT INTO usage (day, device, count) VALUES (?1, ?2, 1) ON CONFLICT(day, device) DO UPDATE SET count = count + 1";
  await env.DB.batch([env.DB.prepare(upsert).bind(day, device), env.DB.prepare(upsert).bind(day, "*")]);
  return { ok: true, remaining: FREE_DAILY_TASKS - mine - 1 };
}

async function readBody(request, max) {
  const declared = parseInt(request.headers.get("content-length") || "0", 10);
  if (declared > max) return null;
  const buffer = await request.arrayBuffer();
  return buffer.byteLength > max ? null : new Uint8Array(buffer);
}

async function handleAgent(request, env, ctx) {
  const bytes = await readBody(request, MAX_AGENT_BODY);
  if (!bytes) return fail(413, "too_large", "요청이 너무 큽니다. 첨부 파일을 줄여 주세요.");
  let body;
  try { body = JSON.parse(new TextDecoder().decode(bytes)); } catch { return fail(400, "bad_json", "요청 형식이 올바르지 않습니다."); }
  const device = await deviceHash(body && body.device_id);
  if (!device) return fail(400, "bad_device", "기기 식별자가 없습니다.");

  let remaining = null;
  if (!body.resume) {
    let quota;
    try { quota = await consume(env, device); } catch { return fail(503, "quota_unavailable", "사용량을 확인하지 못했습니다. 잠시 뒤 다시 시도해 주세요."); }
    if (!quota.ok) return fail(429, quota.code, quota.message);
    remaining = quota.remaining;
  }

  const { readable, writable } = new TransformStream();
  const writer = writable.getWriter();
  const encoder = new TextEncoder();
  let chain = Promise.resolve();
  const emit = (event, data) => {
    // 줄 구분으로 해석될 수 있는 유니코드 문자(U+0085, U+2028, U+2029)는 이스케이프해서 한 줄을 지킨다.
    const line = JSON.stringify(data).replace(/[\u0085\u2028\u2029]/g, (c) => "\\u" + c.charCodeAt(0).toString(16).padStart(4, "0"));
    chain = chain.then(() => writer.write(encoder.encode(`event: ${event}\ndata: ${line}\n\n`))).catch(() => {});
  };

  const work = (async () => {
    try {
      if (remaining !== null) emit("usage", { remaining_today: remaining, daily_limit: FREE_DAILY_TASKS });
      const provider = makeProvider(bindingRunner(env.AI));
      const result = await runAgent({ provider, body, emit });
      emit("done", { status: result.status });
    } catch (error) {
      console.log("agent_error", error && error.name);   // 내용은 기록하지 않는다
      emit("error", { code: "internal", message: "작업을 처리하는 중 서버 오류가 발생했습니다." });
      emit("done", { status: "failed" });
    } finally {
      await chain;
      try { await writer.close(); } catch { /* 클라이언트가 먼저 끊은 경우 */ }
    }
  })();
  ctx.waitUntil(work);

  return new Response(readable, {
    headers: { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store", "x-accel-buffering": "no" },
  });
}

async function handleExtract(request) {
  const bytes = await readBody(request, MAX_EXTRACT_BODY);
  if (!bytes) return fail(413, "too_large", "파일이 너무 큽니다. 8MB 이하의 파일만 분석할 수 있습니다.");
  if (bytes.length < 22) return fail(400, "empty", "파일이 비어 있습니다.");
  let name = "";
  try { name = decodeURIComponent(request.headers.get("x-file-name") || ""); } catch { name = ""; }
  try {
    const doc = await extractDocument(bytes, name);
    if (!doc.text.trim()) return fail(422, "no_text", "파일에서 읽을 수 있는 글자를 찾지 못했습니다.");
    const max = LIMITS.fileChars;
    return json({ kind: doc.kind, text: doc.text.slice(0, max), chars: doc.text.length, truncated: doc.truncated || doc.text.length > max, sheets: doc.sheets });
  } catch (error) {
    if (error instanceof ExtractError) return fail(422, "unreadable", error.message);
    return fail(422, "unreadable", "파일을 읽지 못했습니다. 손상되었거나 암호가 걸린 파일일 수 있습니다.");
  }
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/health") return json({ ok: true, service: "nextai-api" });

    if (env.LIMITER) {
      const ip = request.headers.get("cf-connecting-ip") || "unknown";
      const { success } = await env.LIMITER.limit({ key: ip });
      if (!success) return fail(429, "rate_limited", "요청이 너무 많습니다. 잠시 뒤 다시 시도해 주세요.");
    }

    if (request.method === "GET" && url.pathname === "/v1/limits") {
      const device = await deviceHash(request.headers.get("x-device-id"));
      if (!device) return fail(400, "bad_device", "기기 식별자가 없습니다.");
      let used = 0;
      try { used = await usedToday(env, device, seoulDay()); } catch { return fail(503, "quota_unavailable", "사용량을 확인하지 못했습니다."); }
      return json({
        daily_limit: FREE_DAILY_TASKS, remaining_today: Math.max(0, FREE_DAILY_TASKS - used),
        max_files: LIMITS.files, max_file_chars: LIMITS.fileChars, max_upload_bytes: MAX_EXTRACT_BODY,
      });
    }
    if (request.method === "POST" && url.pathname === "/v1/agent") return handleAgent(request, env, ctx);
    if (request.method === "POST" && url.pathname === "/v1/extract") return handleExtract(request);
    return fail(404, "not_found", "없는 주소입니다.");
  },
};
