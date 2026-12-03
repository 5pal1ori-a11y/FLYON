# Picko

사고 싶은 것을 말·글·사진으로 알려 주면 조건을 이해하고, 실제 판매 중인 상품을 찾아 비교해 주고, 구매 페이지로 연결하는 AI 쇼핑 도우미.

- `backend/` — FastAPI 서버(공급처 어댑터, AI 에이전트, 인증, 관리자 페이지)
- `Picko/` + `project.yml` — iOS 앱(SwiftUI, iOS 17+)
- `docs/` — 설계 문서

## 지금 되는 것과 안 되는 것

| | |
|---|---|
| 되는 것 | 서버·앱 전체 흐름(검색 → 추천 → 상세 → 비교 → 관심 → 구매 링크), 로그인, 관리자 페이지. 개발용 샘플 공급처로 검증 |
| 키가 필요한 것 | **실제 상품 데이터**(쿠팡 파트너스 키), LLM 요약(Anthropic 키), 푸시(APNs 키), Apple 로그인(개발자 계정 설정) |
| 아직 없는 것 | 인앱결제, 리뷰 분석, 제휴 전환 웹훅 |

자세한 상태표: [`docs/DEVELOPMENT_PLAN.md`](docs/DEVELOPMENT_PLAN.md)

## 서버 실행

```bash
cd Picko/backend
cp .env.example .env
docker compose up -d
```

- API 문서: http://localhost:8000/docs
- 관리자 페이지: http://localhost:8000/admin (`.env` 의 `ADMIN_EMAIL`, `ADMIN_PASSWORD` 로 최초 계정 생성)
- 개발 중 샘플 데이터로 화면을 보려면 `.env` 에 `ENABLE_MOCK_PROVIDER=true` (운영 환경에서는 무시됨)

Docker 없이:

```bash
cd Picko/backend
python -m venv .venv && . .venv/bin/activate
pip install ".[dev]"
alembic upgrade head
uvicorn app.main:app --reload
python -m app.worker        # 가격 알림·정리 워커(별도 터미널)
pytest -q                   # 테스트(PostgreSQL 필요)
```

## 앱 실행

```bash
brew install xcodegen
cd Picko
xcodegen generate
open Picko.xcodeproj
```

- 디버그 빌드는 기본으로 `http://localhost:8000` 에 연결한다.
- 배포 빌드는 `project.yml` 의 `PICKO_API_BASE_URL` 에 서버의 HTTPS 주소를 넣는다.
- 앱에는 API 키가 없다. 모든 외부 호출은 서버가 한다.

## 문서

| 문서 | 내용 |
|---|---|
| [PRD](docs/PRD.md) | 제품 요구사항 |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | 구조, 공급처 어댑터, AI 흐름, 보안 |
| [DATABASE](docs/DATABASE.md) | 테이블 설계 |
| [API_SPEC](docs/API_SPEC.md) | API 목록과 규칙 |
| [DESIGN_SYSTEM](docs/DESIGN_SYSTEM.md) | 색·글꼴·컴포넌트·상태 규칙 |
| [PROVIDERS](docs/PROVIDERS.md) | 공급처 조사와 허용 범위 |
| [DEVELOPMENT_PLAN](docs/DEVELOPMENT_PLAN.md) | 진행 상태, 사용자가 제공할 것 |
| [TEST_REPORT](docs/TEST_REPORT.md) | 테스트 방법과 결과 |
| [LEGAL_CHECKLIST](docs/LEGAL_CHECKLIST.md) | 출시 전 법적 점검표 |

## CI

| 워크플로 | 하는 일 |
|---|---|
| `picko-backend-tests` | 린트, 마이그레이션 적용/되돌리기, 테스트(PostgreSQL) |
| `picko-build-check` | iOS 시뮬레이터용 컴파일(서명 없음) |
| `picko-screenshots` | 러너에서 서버(샘플 공급처) + 시뮬레이터를 띄워 주요 화면 캡처 → `picko-screenshots` 브랜치 |
