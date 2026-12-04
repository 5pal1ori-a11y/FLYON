# 데이터베이스 설계

PostgreSQL 16, SQLAlchemy 2(비동기) + Alembic. 모델 정의는 `backend/app/models.py`, 마이그레이션은 `backend/alembic/versions/`.
이 문서의 컬럼 목록은 모델에서 자동 추출했다.

## 설계 원칙

- **상품과 오퍼를 분리한다.** `products` 는 '같은 물건', `product_offers` 는 '어느 판매처가 얼마에 파는가'. 가격 비교는 한 상품의 오퍼들을 나란히 놓는 것이다.
- **중복 병합은 확실할 때만.** 바코드(GTIN)가 같거나 브랜드+모델번호가 같을 때만 같은 상품으로 묶는다. 불확실하면 `offer:{공급처}:{상품ID}` 키로 따로 둔다(잘못 묶어 다른 상품의 가격을 보여 주는 것보다 안전).
- **모르는 값은 null.** 가격·배송비·재고를 공급처가 주지 않으면 0 이나 추정값을 넣지 않는다.
- **공급처 약관을 데이터로 다룬다.** `providers.data_policy` 가 보관 기간·가격 추적·이미지 사용·AI 분석 허용 여부를 정하고, 코드가 이를 따른다. 기본값은 모두 '허용 안 함'.
- **삭제는 진짜 삭제.** 회원 탈퇴 시 FK `ON DELETE CASCADE` 로 개인 데이터가 함께 지워진다.

## 관계 요약

```
users ─┬─ user_preferences (1:1)      categories (트리) ── products ─┬─ product_offers ── providers
       ├─ refresh_tokens              brands ────────────┘           ├─ product_variants
       ├─ wishlists ── products                                      └─ price_history
       ├─ price_alerts ── products     product_offers ── affiliate_clicks
       ├─ comparisons ── comparison_items ── products
       ├─ ai_conversations ── ai_messages
       ├─ searches / notification_tokens / subscriptions ── plans
       └─ admin_logs(관리자)           providers ── provider_sync_logs
```

## 요구사항에 명시된 테이블

| 테이블 | 용도 | 컬럼 |
|---|---|---|
| `users` | 회원. 이메일(+argon2 해시) 또는 Apple 계정(sub). 동의 시각(약관·개인정보·만 14세), 요금제(tier), 관리자 여부 | `id` PK, `email`, `password_hash`, `apple_sub`, `apple_refresh_token`, `display_name`, `is_admin`, `is_active`, `tier`, `terms_agreed_at`, `privacy_agreed_at`, `age_confirmed_at`, `created_at`, `updated_at` |
| `user_preferences` | 쇼핑 취향: 예산, 선호·제외 브랜드, 우선순위, 개인화·기록 저장 동의 | `user_id` PK → users.id, `budget_min`, `budget_max`, `preferred_brands`, `excluded_brands`, `priorities`, `personalization_enabled`, `save_history_enabled`, `updated_at` |
| `categories` | 카테고리 트리. 검색어(search_keyword), 비교 속성(compare_attributes), 아이콘, 정렬, 활성 여부 — 전부 관리자 페이지에서 수정 | `id` PK, `parent_id` → categories.id, `slug`, `name`, `icon`, `search_keyword`, `compare_attributes`, `sort_order`, `is_active`, `created_at`, `updated_at` |
| `brands` | 브랜드 사전(정규화 이름) | `id` PK, `name`, `normalized_name`, `created_at` |
| `products` | 정규화된 상품. match_key(바코드 또는 브랜드+모델번호)가 같으면 하나로 묶인다. is_mock 은 개발용 샘플 표시 | `id` PK, `category_id` → categories.id, `brand_id` → brands.id, `canonical_name`, `model_number`, `barcode`, `description`, `attributes`, `representative_image_url`, `match_key`, `source_category`, `is_mock`, `created_at`, `updated_at` |
| `product_variants` | 색상·용량 등 옵션(공급처가 옵션을 제공할 때 사용) | `id` PK, `product_id` → products.id, `sku`, `option_data`, `barcode`, `created_at` |
| `product_offers` | 판매처별 가격(오퍼). (provider_id, external_product_id) 유일. 가격·배송비 null = 공급처 미제공. expires_at 이후 정리 대상 | `id` PK, `product_id` → products.id, `variant_id` → product_variants.id, `provider_id` → providers.id, `external_product_id`, `external_variant_id`, `title`, `seller_name`, `price`, `shipping_fee`, `discount_price`, `currency`, `option_data`, `product_url`, `image_url`, `availability_status`, `raw`, `is_mock`, `data_updated_at`, `created_at`, `updated_at` |
| `providers` | 데이터 공급처. 사용 여부와 data_policy(보관 시간, 캐시, 가격 추적·이력·이미지·AI 분석 허용 여부, 호출 한도) | `id` PK, `code`, `name`, `is_enabled`, `data_policy`, `notes`, `last_health_status`, `last_health_detail`, `last_health_at`, `created_at`, `updated_at` |
| `provider_sync_logs` | 공급처 호출 기록(성공/실패, 응답 시간, 오류) | `id` PK, `provider_id` → providers.id, `operation`, `status`, `http_status`, `latency_ms`, `result_count`, `error`, `created_at` |
| `price_history` | 가격 이력. 공급처 정책이 price_history 를 허용할 때만 기록 | `id` PK, `offer_id` → product_offers.id, `price`, `shipping_fee`, `discount_price`, `recorded_at` |
| `searches` | 검색 기록(검색어, 종류, 결과 수, 응답 시간, 처리 방식). 사용자가 기록 저장을 끄면 user_id 없이 통계용으로만 남는다 | `id` PK, `user_id` → users.id, `device_id`, `query`, `kind`, `filters`, `result_count`, `mode`, `latency_ms`, `error`, `created_at` |
| `comparisons` | 비교 묶음 | `id` PK, `user_id` → users.id, `device_id`, `title`, `analysis`, `created_at` |
| `comparison_items` | 비교에 담긴 상품(최대 4개) | `id` PK, `comparison_id` → comparisons.id, `product_id` → products.id, `position` |
| `wishlists` | 관심 상품(저장 시점 가격 포함) | `id` PK, `user_id` → users.id, `product_id` → products.id, `price_when_added`, `created_at` |
| `price_alerts` | 목표 가격 알림. status: watching / triggered / unsupported(공급처가 추적을 허용하지 않음) | `id` PK, `user_id` → users.id, `product_id` → products.id, `target_price`, `is_active`, `status`, `last_price`, `last_checked_at`, `triggered_at`, `created_at`, `updated_at` |
| `ai_conversations` | AI 대화(회원 또는 기기 ID 소유). state 에 직전 검색 조건 저장 | `id` PK, `user_id` → users.id, `device_id`, `title`, `state`, `created_at`, `updated_at` |
| `ai_messages` | 대화 메시지와 AI 응답 payload | `id` PK, `conversation_id` → ai_conversations.id, `role`, `content`, `payload`, `created_at` |
| `affiliate_clicks` | 구매 링크 클릭 기록(제휴 여부, 당시 가격) | `id` PK, `offer_id` → product_offers.id, `provider_id` → providers.id, `user_id` → users.id, `device_id`, `is_affiliate`, `destination_url`, `order_amount`, `commission`, `converted_at`, `created_at` |
| `notification_tokens` | APNs 기기 토큰 | `id` PK, `user_id` → users.id, `token`, `platform`, `environment`, `created_at`, `updated_at` |
| `subscriptions` | 구독 상태(인앱결제 연동 전 — 구조만 준비) | `id` PK, `user_id` → users.id, `plan_code` → plans.code, `status`, `store`, `original_transaction_id`, `expires_at`, `created_at`, `updated_at` |
| `admin_logs` | 관리자 작업 기록 | `id` PK, `admin_id` → users.id, `action`, `target`, `detail`, `created_at` |

## 추가한 테이블과 이유

| 테이블 | 용도 | 컬럼 |
|---|---|---|
| `plans` | 요금제 정의(FREE/PLUS/PRO). 가격·한도·기능을 관리자가 수정 | `code` PK, `name`, `price_krw`, `daily_ai_searches`, `max_wishlist`, `price_alerts_enabled`, `features`, `apple_product_id`, `is_active`, `sort_order` |
| `system_settings` | 운영 설정(결제 적용 여부, 한도, 약관·개인정보 처리방침 주소, 고객센터 메일) | `key` PK, `value`, `updated_at` |
| `usage_counters` | 일일 AI 검색 사용량(회원/기기/IP) | `subject` PK, `day` PK, `kind` PK, `count` |
| `refresh_tokens` | 리프레시 토큰의 해시(원문 저장 안 함). 1회용 교체·폐기 추적 | `id` PK, `user_id` → users.id, `token_hash`, `expires_at`, `revoked_at`, `created_at` |
| `data_issues` | 데이터 오류 신고·자동 감지 내역 | `id` PK, `kind`, `provider_code`, `offer_id` → product_offers.id, `detail`, `resolved`, `created_at` |
| `coupons` | 사용자가 직접 등록한 쿠폰(쇼핑몰에서 가져오지 않음). 탈퇴 시 연쇄 삭제 | `id` PK, `user_id` → users.id, `mall`(빈 값=모든 쇼핑몰), `name`, `kind`(percent/amount), `value`, `min_order`, `max_discount`, `expires_on`, `created_at` |

## 유일 제약

| 테이블 | 컬럼 |
|---|---|
| `brands` | normalized_name |
| `categories` | slug |
| `providers` | code |
| `users` | email; apple_sub |
| `notification_tokens` | token |
| `products` | match_key |
| `refresh_tokens` | token_hash |
| `subscriptions` | original_transaction_id |
| `comparison_items` | comparison_id, product_id |
| `price_alerts` | user_id, product_id |
| `wishlists` | user_id, product_id |
| `product_offers` | provider_id, external_product_id |

## 데이터 보관

- 오퍼(`product_offers`)는 공급처 정책의 `retention_hours` 가 지나면 워커(`python -m app.worker`)가 지운다. 관심 상품·가격 알림이 걸린 상품은 사용자가 지우기 전까지 유지하되, 가격은 다시 조회한 값만 보여 준다.
- 가격 이력은 공급처가 허용한 경우에만 쌓인다. 현재 쿠팡 어댑터 기본 정책은 `price_history: false`(공급처 확인 필요)라 이력이 쌓이지 않는다.
- 검색 기록은 사용자가 '기록 저장'을 끄면 계정과 연결하지 않는다.

## 마이그레이션

```bash
cd Picko/backend
alembic upgrade head        # 적용
alembic revision --autogenerate -m "설명"   # 모델 변경 후 새 마이그레이션
```
