# Picko 서버 배포

운영 주소: `https://picko-api.tyopal18.workers.dev` (상태 확인: `/health`)

| 구성 | 내용 |
|---|---|
| 서버 | Cloudflare Worker `picko-api` → Container(`backend/Dockerfile`, FastAPI). 20분간 요청이 없으면 멈추고, 다음 요청 때 다시 켜진다(첫 응답이 수 초 늦을 수 있음) |
| DB | Supabase 프로젝트 FLYON 의 **`picko` 스키마**. 전용 계정 `picko_app` 은 이 스키마만 쓴다(다른 앱의 `public` 테이블과 분리) |
| 마이그레이션 | 컨테이너가 시작할 때 `alembic upgrade head` |
| 캐시 | Redis 없이 메모리 캐시(인스턴스 1대) |

## 비밀 값

저장소에 두지 않는다. Cloudflare 에만 저장한다.

```bash
npx wrangler secret put DATABASE_URL
```

| 이름 | 상태 |
|---|---|
| `DATABASE_URL`, `JWT_SECRET` | 설정됨 |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD` | 미설정 — 넣으면 다음 시작 때 관리자 계정이 만들어진다 |
| `ADPICK_KEY` | 설정됨 — 애드픽 비즈 제휴몰 검색. Worker 에만 두고 컨테이너에는 넘기지 않는다 |
| `ADPICK_PROXY_TOKEN` | 설정됨 — 컨테이너가 Worker 의 `/__adpick` 을 부를 때 쓰는 내부 인증 값(무작위 생성) |
| `COUPANG_ACCESS_KEY`, `COUPANG_SECRET_KEY`, `COUPANG_SUB_ID` | 미설정 — 쿠팡 상품은 나오지 않음 |
| `APPLE_*`, `APNS_*` | 미설정 — Apple 로그인 폐기·푸시 불가 |

## 새 버전 올리기

```bash
docker build --platform linux/amd64 -t picko-api:TAG Picko/backend
```

```bash
cd Picko/deploy && npm install && npx wrangler containers push picko-api:TAG
```

`wrangler.jsonc` 의 `image` 태그를 바꾼 뒤:

```bash
npx wrangler deploy
```

## 알아둘 점

- 애드픽은 컨테이너에서 직접 부르면 접속 IP 에 따라 403 으로 거부한다(2026-12-04 실측). 그래서 컨테이너는 Worker 의 `/__adpick/malls`, `/__adpick/search` 를 거쳐 부르고, Worker 가 키를 붙여 애드픽에 전달한다.

- 컨테이너가 멈춰 있는 동안에는 백그라운드 작업(가격 알림 확인, 보관 기간 지난 데이터 정리)이 돌지 않는다. 항상 켜 두려면 `src/index.js` 의 `sleepAfter` 를 늘리거나 주기 호출(Cron Trigger)을 추가한다. 켜 두는 시간만큼 Cloudflare Containers 사용료가 든다.
- 메모리 캐시와 요청 제한 카운터는 컨테이너가 다시 켜지면 초기화된다.
