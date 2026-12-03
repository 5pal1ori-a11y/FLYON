# 아키텍처

## 한눈에 보기

```
iOS 앱 (SwiftUI)
   │  HTTPS, JSON  (앱은 이 서버만 호출한다. 외부 공급처 키는 앱에 없다)
   ▼
FastAPI 서버 (모듈형 모놀리스, 프로세스 1개)
   ├─ routers/        HTTP 입출력, 권한 검사
   ├─ ai/             의도 분석 → 검색 → 점수 계산 → 설명 생성
   ├─ providers/      공급처 어댑터 (쿠팡 파트너스, 개발용 Mock, …)
   ├─ catalog.py      정규화 · 중복 병합 · 저장
   ├─ search_service  공급처 통합 검색, 상태 판정
   ├─ security.py     비밀번호 해시, JWT, Apple 토큰 검증
   └─ admin_static/   관리자 웹 페이지 (/admin)
   │
   ├─ PostgreSQL   모든 영속 데이터
   ├─ Redis        검색 캐시, 요청 제한 (없으면 메모리로 대체)
   └─ 워커(python -m app.worker)   가격 알림 확인, 만료 데이터 정리
```

## 왜 이 구조인가

- **모듈형 모놀리스.** 개발자 한 명이 운영한다는 전제. 배포 단위는 서버 1개 + 워커 1개 + DB + Redis. 마이크로서비스의 운영 부담을 지지 않는다. 모듈 경계(공급처, AI, 카탈로그)는 폴더와 인터페이스로 지킨다.
- **Celery 대신 단순 워커.** 주기 작업이 두 가지(가격 확인, 만료 정리)뿐이라 asyncio 루프 하나로 충분하다. 작업이 늘면 같은 함수를 Celery/ARQ 태스크로 감싸면 된다(`worker.py` 의 `run_price_check`, `purge_expired`).
- **서버가 모든 외부 호출을 대신한다.** API 키는 서버 환경 변수에만 있다. 앱이 직접 공급처를 부르지 않으므로 키 유출·약관 위반·버전 강제 업데이트 문제가 없다.

## 공급처 어댑터 (Provider Adapter)

`providers/base.py` 의 `ProviderAdapter` 가 계약이다.

| 메서드 | 역할 |
|---|---|
| `search_products(query)` | 검색 → `RawOffer` 목록 |
| `get_product(id)` / `get_offer(id)` | 단건 조회(지원하는 공급처만) |
| `normalize_response(raw)` | 공급처 응답 → 공통 형식 |
| `generate_affiliate_link(url)` | 제휴 링크 발급 |
| `check_health()` | 연결 상태 확인(관리자 화면) |

어댑터마다 `DataPolicy` 를 선언한다: 보관 시간, 캐시 시간, 가격 추적·가격 이력·이미지 사용·AI 분석·제휴 허용 여부, 출처 표기 문구, 호출 한도. **기본값은 전부 '허용 안 함'** 이고, 공식 문서로 확인된 것만 켠다. 관리자가 `/admin` 에서 값을 바꿀 수 있다.

새 공급처 추가 절차: ① `providers/<이름>.py` 에 어댑터 작성 → ② `registry.py` 의 목록에 등록 → ③ `.env` 에 키 추가 → ④ 서버 재시작(DB 의 `providers` 행은 자동 생성). 앱·AI·DB 코드는 건드리지 않는다.

한 공급처가 실패해도 다른 공급처 결과는 그대로 돌려준다(`data_status: partial`). 전부 실패하거나 연결된 공급처가 없으면 빈 결과와 함께 사유를 돌려주고, 앱은 그 사유를 그대로 보여 준다. **가짜 결과로 채우지 않는다.**

### Mock 공급처

개발·테스트 전용. `ENABLE_MOCK_PROVIDER=true` **그리고** `ENVIRONMENT` 가 production 이 아닐 때만 등록된다(`config.py: mock_allowed`). 운영 환경에서는 설정을 켜도 무시된다. 샘플 상품은 이름에 `[샘플]`, 데이터에 `is_mock=true` 가 붙고 앱은 '샘플' 표시와 함께 구매 버튼을 막는다.

## AI 검색 흐름

```
사용자 문장
  │ ① 의도 분석      Picko 엔진 — ai/knowledge.py(상품 사전·오타·줄임말) + ai/intent.py
  ▼                   → 검색어, 예산, 용도, 대상, 브랜드, 우선순위, 되물을 질문
  │ ② 공급처 검색    Provider Adapter (엔진은 상품을 '만들지' 않는다)
  ▼
  │ ③ 정규화·병합    catalog.upsert_offers
  ▼
  │ ④ 점수 계산      ai/scoring.py — 순수 함수, 결정적
  ▼                   예산 30 / 용도 30 / 상품 특성 20 / 리뷰 신뢰도 10 / 구매 조건 10
  │ ⑤ 설명 생성      ai/explain.py — 가격 위치·예산 여유·배송·조건 일치 등
  ▼                   계산된 사실만으로 문장 생성
응답: 이해한 조건 + 추천 상품(점수 근거 포함) + 안내 + 이어서 물을 말
```

지켜지는 규칙과 그 구현 위치:

- **상품을 지어내지 않는다** — 추천은 검색 결과에 있는 상품만 대상으로 한다(`orchestrator.py`).
- **수수료는 순위에 영향 없음** — `scoring.py` 는 제휴 여부·수수료율을 입력으로 받지 않는다. 테스트로 고정(`test_ai.py`).
- **없는 데이터로 점수를 주지 않는다** — 리뷰 데이터를 주는 공급처가 없으면 리뷰 항목을 빼고 나머지 가중치를 다시 100%로 맞춘다.
- **외부 AI API 를 쓰지 않는다** — AI 는 자체 제작한 Picko 엔진(사전·규칙·점수 계산)이다. 키도 외부 전송도 없다. `ai/llm.py` 의 `LLMProvider` 는 구현이 없는 확장 훅으로만 남겨 두었다(테스트에서 가짜 모델로 방어 로직 검증).

## 인증·보안

| 항목 | 구현 |
|---|---|
| 비밀번호 | argon2 해시 |
| 토큰 | 액세스 JWT(HS256, 30분) + 리프레시(60일, 1회용 교체, DB 에는 해시만) |
| Apple 로그인 | identity token 을 Apple 공개키(JWKS)로 검증. 탈퇴 시 Apple 토큰 폐기 호출 |
| 권한 | 모든 개인 데이터 조회에 소유자 검사. 관리자 API 는 `is_admin` 별도 검사 |
| 요청 제한 | IP 기준 분당 제한(인증 10, AI 20, 기타 120) + 일일 AI 사용량 |
| 입력 검증 | Pydantic 스키마(길이·범위·형식) |
| 운영 가드 | production 에서 약한 `JWT_SECRET` 이면 서버가 시작을 거부. Mock 공급처 차단 |
| 전송 | HTTPS 는 앞단(로드밸런서/리버스 프록시)에서 종료. 앱은 ATS 로 HTTPS 만 허용(로컬 개발 예외) |
| 관리자 페이지 | CSP·X-Frame-Options 헤더, 토큰은 세션 저장소 |

## iOS 앱 구조

```
Picko/
├─ App/            PickoApp(진입), Brand(이름·로고·색), AppConfig(서버 주소)
├─ DesignSystem/   Theme(색·간격·글꼴 토큰), Components(버튼·칩·상태 화면 등)
├─ Core/           APIClient(actor), Models, AuthStore/AppState, Keychain,
│                  SpeechRecognizer, ImageSearch(Vision OCR), PushManager
└─ Features/       Root, Home, Explore, Search, AI, Product, Compare, Wishlist, My, Auth, Shared
```

- MVVM: 화면마다 `ObservableObject` 모델(예: `SearchModel`, `ChatModel`)이 상태와 API 호출을 맡고, 뷰는 그리기만 한다.
- 전역 상태는 `AuthStore`(로그인)와 `AppState`(설정·카테고리·비교함·관심 상품) 둘뿐.
- 화면 이동은 `Route` enum 하나로 정의하고 탭마다 `Router` 가 경로를 가진다.
- 서버 주소는 빌드 설정 `PICKO_API_BASE_URL` → Info.plist 로 주입. 코드에 주소·키가 없다.

## 배포

```bash
cd Picko/backend
cp .env.example .env      # 값 채우기
docker compose up -d      # api + worker + postgres + redis
```

운영 시에는 관리형 PostgreSQL/Redis 를 쓰고 `DATABASE_URL`, `REDIS_URL` 만 바꾸면 된다. 컨테이너 시작 시 `alembic upgrade head` 가 자동 실행된다.
