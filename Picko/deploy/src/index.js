// Picko 백엔드(FastAPI 컨테이너) 앞단. 요청을 컨테이너 한 대로 넘긴다.
// 비밀 값(DATABASE_URL, JWT_SECRET 등)은 `wrangler secret` 으로만 넣는다. 코드·저장소에 두지 않는다.
import { Container, getContainer } from "@cloudflare/containers";

const PASS_THROUGH = [
  "DATABASE_URL", "JWT_SECRET", "ADMIN_EMAIL", "ADMIN_PASSWORD",
  "APPLE_TEAM_ID", "APPLE_KEY_ID", "APPLE_PRIVATE_KEY",
  "APNS_KEY_ID", "APNS_TEAM_ID", "APNS_PRIVATE_KEY", "APNS_USE_SANDBOX",
  "ADPICK_KEY", "ADPICK_MALLS", "ADPICK_CALLS_PER_MINUTE",
  "COUPANG_ACCESS_KEY", "COUPANG_SECRET_KEY", "COUPANG_SUB_ID",
];

export class PickoServer extends Container {
  defaultPort = 8000;
  sleepAfter = "20m"; // 요청이 없으면 멈춰서 비용을 줄인다. 다음 요청 때 다시 켜진다.

  constructor(ctx, env) {
    super(ctx, env);
    const vars = { ENVIRONMENT: "production", ENABLE_MOCK_PROVIDER: "false", APPLE_BUNDLE_ID: "com.flight.flyon" };
    for (const key of PASS_THROUGH) if (env[key]) vars[key] = env[key];
    this.envVars = vars;
  }
}

export default {
  async fetch(request, env) {
    if (!env.DATABASE_URL || !env.JWT_SECRET) {
      return Response.json({ error: { code: "not_configured", message: "서버 설정이 끝나지 않았어요." } }, { status: 503 });
    }
    const headers = new Headers(request.headers);
    const ip = request.headers.get("CF-Connecting-IP");
    if (ip) headers.set("X-Forwarded-For", ip);
    headers.set("X-Forwarded-Proto", "https");
    return getContainer(env.PICKO, "main").fetch(new Request(request, { headers }));
  },
};
