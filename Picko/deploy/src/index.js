// Picko 백엔드(FastAPI 컨테이너) 앞단. 요청을 컨테이너 한 대로 넘긴다.
// 비밀 값(DATABASE_URL, JWT_SECRET 등)은 `wrangler secret` 으로만 넣는다. 코드·저장소에 두지 않는다.
import { Container } from "@cloudflare/containers";

const PASS_THROUGH = [
  "DATABASE_URL", "JWT_SECRET", "ADMIN_EMAIL", "ADMIN_PASSWORD",
  "APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY",
  "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_PRIVATE_KEY", "APNS_USE_SANDBOX",
  "ADPICK_MALLS", "ADPICK_CALLS_PER_MINUTE", "ADPICK_PROXY_TOKEN",
  "COUPANG_ACCESS_KEY", "COUPANG_SECRET_KEY", "COUPANG_SUB_ID",
];

export class PickoServer extends Container {
  defaultPort = 8000;
  sleepAfter = "20m"; // 요청이 없으면 멈춰서 비용을 줄인다. 다음 요청 때 다시 켜진다.

  constructor(ctx, env) {
    super(ctx, env);
    const vars = { ENVIRONMENT: "production", ENABLE_MOCK_PROVIDER: "false", APPLE_BUNDLE_ID: "com.flight.flyon" };
    for (const key of PASS_THROUGH) if (env[key]) vars[key] = env[key];
    // 애드픽은 컨테이너의 접속 IP 를 거부(403)할 때가 있어, 컨테이너는 이 Worker 의 /__adpick 을 거쳐 부른다.
    if (env.ADPICK_KEY && env.ADPICK_PROXY_TOKEN) vars.ADPICK_PROXY_URL = "https://picko-api.tyopal18.workers.dev/__adpick";
    this.envVars = vars;
  }
}

export default {
  async fetch(request, env) {
    if (!env.DATABASE_URL || !env.JWT_SECRET) {
      return Response.json({ error: { code: "not_configured", message: "서버 설정이 끝나지 않았어요." } }, { status: 503 });
    }
    const url = new URL(request.url);
    if (url.pathname.startsWith("/__adpick/")) {
      // 서버(컨테이너)만 쓰는 내부 경로. 애드픽 키는 여기서만 붙인다.
      if (!env.ADPICK_KEY || !env.ADPICK_PROXY_TOKEN || request.headers.get("X-Picko-Proxy") !== env.ADPICK_PROXY_TOKEN) {
        return Response.json({ error: { code: "not_found", message: "Not Found" } }, { status: 404 });
      }
      const path = url.pathname.slice("/__adpick/".length);
      if (path !== "malls" && path !== "search") return new Response("{}", { status: 404 });
      const upstream = await fetch(`https://biz.adpick.co.kr/api/${env.ADPICK_KEY}/${path}${url.search}`);
      return new Response(upstream.body, { status: upstream.status, headers: { "Content-Type": "application/json" } });
    }
    const headers = new Headers(request.headers);
    const ip = request.headers.get("CF-Connecting-IP");
    if (ip) headers.set("X-Forwarded-For", ip);
    headers.set("X-Forwarded-Proto", "https");
    // 서버를 아시아에 둔다(DB 가 도쿄, 사용자·공급처가 한국). 위치는 인스턴스를 처음 만들 때만 정해진다.
    const stub = env.PICKO.get(env.PICKO.idFromName("apac"), { locationHint: "apac" });
    return stub.fetch(new Request(request, { headers }));
  },
};
