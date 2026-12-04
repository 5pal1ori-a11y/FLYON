# API 명세 (v1)

이 문서의 표는 서버의 OpenAPI 정의에서 자동 추출했다. 요청·응답 필드까지 포함한 전체 명세는 서버 실행 후 `/docs`(Swagger UI) 또는 `/openapi.json` 에서 본다.

## 공통 규칙

- 기본 경로: `/api/v1`
- 인증: `Authorization: Bearer <access token>`. 액세스 토큰 30분, 리프레시 토큰 60일(1회용 — 쓸 때마다 새 토큰으로 교체, 재사용이 감지되면 해당 사용자의 토큰 전부 폐기).
- 비로그인 사용자: `X-Device-Id` 헤더(앱이 만든 임의 UUID)로 AI 대화·일일 한도를 구분한다.
- 오류 형식: `{"error": {"code": "...", "message": "사용자에게 보여 줄 한국어 문구"}}`
- 주요 오류 코드: `validation_error`(422), `unauthorized`(401), `forbidden`(403), `not_found`(404), `rate_limited`(429), `quota_exceeded`(429), `consent_required`(422), `provider_unavailable`
- 요청 제한: 인증 10회/분, AI 20회/분, 그 외 120회/분(IP 기준).
- 금액은 원 단위 문자열 또는 숫자(`"59000.00"`). `null` 은 '공급처가 제공하지 않음'을 뜻하며 0 으로 바꾸지 않는다.
- 검색 응답의 `data_status`: `ok` | `partial`(일부 공급처 실패) | `no_provider`(연결된 공급처 없음) | `all_failed`.

## 인증

| 메서드 | 경로 | 설명 |
|---|---|---|
| POST | `/api/v1/auth/email` | 이메일 회원가입/로그인 |
| POST | `/api/v1/auth/apple` | Apple 로그인 |
| POST | `/api/v1/auth/refresh` | 토큰 갱신(리프레시 토큰은 1회용) |
| POST | `/api/v1/auth/logout` | 로그아웃(리프레시 토큰 폐기) |

## 사용자

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/users/me` | Me |
| PATCH | `/api/v1/users/me` | Update Me |
| DELETE | `/api/v1/users/me` | 회원 탈퇴(모든 개인 데이터 삭제) |
| GET | `/api/v1/users/preferences` | Get Preferences |
| PATCH | `/api/v1/users/preferences` | Patch Preferences |
| GET | `/api/v1/users/searches` | 검색 기록 |
| DELETE | `/api/v1/users/searches` | 검색 기록·AI 대화·비교 기록 전체 삭제 |
| POST | `/api/v1/notifications/tokens` | APNs 기기 토큰 등록 |
| DELETE | `/api/v1/notifications/tokens/{token}` | Unregister Token |
| GET | `/api/v1/plans` | 요금제 목록 |

## 상품

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/categories` | 전체 카테고리(트리) |
| GET | `/api/v1/categories/{category_id}` | Category |
| GET | `/api/v1/products/search` | 상품 검색(공급처 통합) |
| GET | `/api/v1/categories/{category_id}/products` | 카테고리 상품 |
| GET | `/api/v1/products/{product_id}` | 상품 상세(판매처별 오퍼 포함) |
| GET | `/api/v1/products/{product_id}/offers` | 판매처별 가격 |
| GET | `/api/v1/products/{product_id}/price-history` | 가격 이력(공급처가 허용한 경우만) |
| GET | `/api/v1/offers/{offer_id}` | 오퍼 상세 |
| POST | `/api/v1/offers/{offer_id}/click` | 구매 페이지 이동(클릭 기록 + 링크 발급) |
| POST | `/api/v1/webhooks/affiliate/{provider}` | 제휴 전환 웹훅(공급처별 서명 검증 구현 전까지 비활성) |

## AI

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/ai/usage` | 오늘 AI 검색 사용량 |
| POST | `/api/v1/ai/search` | 자연어 AI 상품 검색(단발) |
| POST | `/api/v1/ai/image-search` | 사진으로 상품 검색 |
| POST | `/api/v1/ai/conversations` | 대화 시작(첫 메시지를 함께 보낼 수 있음) |
| GET | `/api/v1/ai/conversations` | 대화 목록 |
| GET | `/api/v1/ai/conversations/{conversation_id}` | 대화 상세 |
| DELETE | `/api/v1/ai/conversations/{conversation_id}` | Delete Conversation |
| POST | `/api/v1/ai/conversations/{conversation_id}/messages` | 메시지 보내기 → AI 응답 |

## 비교

| 메서드 | 경로 | 설명 |
|---|---|---|
| POST | `/api/v1/comparisons` | 상품 비교 생성(2~4개) |
| GET | `/api/v1/comparisons/{comparison_id}` | Get Comparison |
| DELETE | `/api/v1/comparisons/{comparison_id}` | Delete Comparison |

## 관심 상품

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/wishlists` | List Wishlist |
| POST | `/api/v1/wishlists` | Add Wishlist |
| DELETE | `/api/v1/wishlists/{wishlist_id}` | Remove Wishlist |

## 가격 알림

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/price-alerts` | List Alerts |
| POST | `/api/v1/price-alerts` | 목표 가격 알림. 공급처가 가격 추적을 허용하지 않으면 status=unsupported 로 저장 |
| PATCH | `/api/v1/price-alerts/{alert_id}` | Patch Alert |
| DELETE | `/api/v1/price-alerts/{alert_id}` | Delete Alert |

## 장바구니·쿠폰

| 메서드 | 경로 | 인증 | 설명 |
|---|---|---|---|
| POST | `/api/v1/cart/parse` | 선택 | `{text}`(기기에서 읽은 캡처 글자, 이미지는 받지 않음) → `{items:[{name, price, quantity}], notice}` |
| POST | `/api/v1/cart/match` | 선택 | `{name, price?, quantity?}` → `{status: ok/not_found/busy/failed/no_provider, query, candidates[], best_offer_id, saving, notice}`. 후보마다 `price`, `coupon_discount`, `final_price`, `certainty`(same/similar), `caution`. 주의 문구가 있는 후보는 최저가·절약 금액 계산에서 제외. 로그인 상태면 등록한 쿠폰을 적용 |
| GET | `/api/v1/coupons` | 필수 | 내 쿠폰 목록 |
| POST | `/api/v1/coupons` | 필수 | 쿠폰 등록 `{mall?, name, kind: percent/amount, value, min_order?, max_discount?, expires_on?}` (최대 50개) |
| DELETE | `/api/v1/coupons/{id}` | 필수 | 쿠폰 삭제 |
| POST | `/api/v1/coupons/parse` | 필수 | `{text}`(쿠폰 캡처 글자) → 등록 양식 초안. 저장하지 않음 |

## 관리자

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/admin/dashboard` | 대시보드 |
| GET | `/api/v1/admin/users` | 사용자 목록 |
| PATCH | `/api/v1/admin/users/{user_id}` | 사용자 상태·등급 변경 |
| GET | `/api/v1/admin/products` | 저장된 상품(공급처 캐시) |
| DELETE | `/api/v1/admin/products/{product_id}` | 상품 삭제(잘못 병합된 상품 정리) |
| GET | `/api/v1/admin/categories` | 카테고리(비활성 포함) |
| POST | `/api/v1/admin/categories` | 카테고리 추가 |
| PUT | `/api/v1/admin/categories/{category_id}` | 카테고리 수정 |
| DELETE | `/api/v1/admin/categories/{category_id}` | 카테고리 삭제(하위 포함) |
| GET | `/api/v1/admin/providers` | 데이터 공급처 + 연결 상태 |
| PATCH | `/api/v1/admin/providers/{provider_id}` | 공급처 활성화·데이터 정책 변경 |
| POST | `/api/v1/admin/providers/{provider_id}/health` | 공급처 API 연결 점검(실제 호출 1회) |
| GET | `/api/v1/admin/provider-logs` | 공급처 호출 로그 |
| GET | `/api/v1/admin/searches` | 검색 로그 (kind=ai 로 AI 요청 로그) |
| GET | `/api/v1/admin/data-issues` | 상품·가격 데이터 오류 |
| POST | `/api/v1/admin/data-issues/{issue_id}/resolve` | Resolve Issue |
| GET | `/api/v1/admin/clicks` | 제휴 클릭 통계 |
| GET | `/api/v1/admin/subscriptions` | 구독 통계 + 요금제 |
| PATCH | `/api/v1/admin/plans/{code}` | 요금제 가격·한도 변경 |
| GET | `/api/v1/admin/settings` | 시스템 설정 |
| PUT | `/api/v1/admin/settings/{key}` | 시스템 설정 변경 |
| POST | `/api/v1/admin/jobs/price-check` | 가격 확인 작업 즉시 실행 |
| POST | `/api/v1/admin/jobs/purge` | 보관 기한이 지난 공급처 데이터 삭제 |
| GET | `/api/v1/admin/logs` | 관리자 작업 로그 |

## 시스템

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/health` | 헬스 체크 |
| GET | `/api/v1/config` | 앱 공개 설정(브랜드, 법적 고지 링크, 연결 상태) |

## AI 검색 응답 형식 (`POST /ai/search`, 대화 메시지의 `payload`)

```json
{
  "message": "조건에 맞는 상품 3개를 찾았어요.",
  "mode": "rules | llm",
  "conditions": ["무선 이어폰", "15만 원 이하", "선물용"],
  "clarifying_question": null,
  "products": [{
    "product": { "id": 1, "name": "...", "lowest_price": "129000.00", "offers": [ ... ] },
    "score": 82.5,
    "breakdown": { "budget": 0.9, "purpose": 1.0, "attributes": 0.7, "reviews": null, "purchase": 0.8 },
    "over_budget": false,
    "reason": "...", "pros": ["..."], "cons": ["..."], "best_for": null,
    "analysis_source": "rules | llm"
  }],
  "providers": [{ "code": "coupang", "name": "쿠팡", "status": "ok" }],
  "data_status": "ok", "notices": [], "suggestions": ["더 저렴한 걸로"],
  "usage": { "limit": 10, "used": 1, "remaining": 9 }
}
```

- `reviews` 가 `null` 인 것은 리뷰 데이터를 제공하는 공급처가 아직 없기 때문이다. 이때 나머지 가중치를 다시 100%로 맞춰 계산한다.
- `products[].product.id` 는 항상 공급처 검색 결과에서 온 상품이다. 검색 결과에 없는 ID 는 응답에 나올 수 없다. 현재 `mode`·`analysis_source` 는 항상 `rules`(자체 엔진)이다.
