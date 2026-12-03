# 디자인 시스템

코드 위치: `Picko/DesignSystem/Theme.swift`(토큰), `Components.swift`(공통 컴포넌트), `App/Brand.swift`(브랜드).
화면 코드에서는 색·간격·모서리·글꼴 값을 직접 쓰지 않고 항상 토큰을 쓴다.

## 방향

- 흰 바탕, 검정 글자, 넉넉한 여백. 상품 사진과 가격이 주인공이고 UI 는 물러선다.
- 그라데이션·그림자·장식 아이콘을 쓰지 않는다. 구분은 여백과 옅은 면(surface)으로 한다.
- 포인트 색은 **한 가지**(#FF5430)이고 '가격이 내려감 / 최저가 / 관심(하트)' 같은 의미 있는 순간에만 쓴다. 버튼은 검정이다.
- 문구는 해요체로 짧게. 사용자가 다음에 할 수 있는 행동을 함께 적는다.

## 브랜드

| 항목 | 값 |
|---|---|
| 이름 | Picko (`Brand.name`) |
| 로고 | `LogoMark`(심벌), `LogoWordmark`(글자) — 템플릿 이미지라 라이트/다크에서 자동 반전 |
| 앱 아이콘 | 흰 바탕 + 검정 심벌 (`Assets.xcassets/AppIcon`) |
| 포인트 색 | 라이트 #FF5430 / 다크 #FF7352 |

이름·로고·색을 바꿀 때는 `Brand.swift` 와 Assets 3개(LogoMark, LogoWordmark, AppIcon), `project.yml` 의 `CFBundleDisplayName` 만 고친다.

## 색 (`Theme.Palette`)

| 토큰 | 라이트 | 다크 | 쓰임 |
|---|---|---|---|
| `background` | #FFFFFF | #0B0B0C | 화면 바탕 |
| `surface` | #F6F6F7 | #17171A | 카드, 입력창, 보조 버튼 |
| `surfaceStrong` | #EDEDEF | #222226 | 눌린 상태, 태그 바탕 |
| `line` | #E6E6E9 | #2A2A2F | 구분선 |
| `ink` | #111113 | #F5F5F6 | 본문, 주 버튼 |
| `inkSecondary` | #5C5C66 | #A5A5AE | 보조 설명 |
| `inkTertiary` | #9A9AA3 | #6C6C75 | 캡션, 비활성 아이콘 |
| `onInk` | #FFFFFF | #111113 | 주 버튼 위 글자 |
| `accent` | #FF5430 | #FF7352 | 최저가, 관심, 녹음 중 |
| `positive` | #0E8A5F | #3CCB96 | 가격 내림, 장점 |
| `warning` / `warningSurface` | #B25E00 / #FFF6E5 | #F2A93B / #2B2212 | 안내·주의, 샘플 표시 |
| `danger` | #D92D20 | #FF6B5E | 탈퇴 등 되돌릴 수 없는 동작 |

본문 대비: ink/background 18:1, inkSecondary/background 6.6:1 (WCAG AA 충족). inkTertiary 는 2.8:1 이라 **필수 정보에는 쓰지 않고** 캡션·장식에만 쓴다.

## 글꼴 (`TextStyle`)

Pretendard(SIL OFL, 앱에 포함). 모든 스타일이 Dynamic Type 을 따른다(`relativeTo:`).

| 스타일 | 굵기 / 크기 | 쓰임 |
|---|---|---|
| `display` | Bold 28 | 화면 첫 문장 |
| `title` | Bold 22 | 섹션 큰 제목, 시트 제목 |
| `headline` | SemiBold 17 | 섹션 제목, 상품명(상세) |
| `body` / `bodyStrong` | Regular / SemiBold 16 | 본문, 목록 항목 |
| `callout` | Medium 14 | 보조 설명, 칩 |
| `caption` / `captionStrong` | Regular / SemiBold 13 | 출처, 시각, 고지 |
| `price` / `priceLarge` | Bold 17 / 26 | 가격 |

## 간격·모서리

- 간격(`Theme.Space`): 4 · 8 · 12 · 16 · 20 · 28 · 40. 화면 좌우 여백 20.
- 모서리(`Theme.Radius`): 10(칩·작은 이미지) · 14(버튼·입력창) · 20(카드). 모두 continuous.
- 터치 영역: 최소 44×44pt (`Theme.minTouch`).

## 컴포넌트

| 컴포넌트 | 설명 |
|---|---|
| `PrimaryButtonStyle` | 검정 꽉 찬 버튼, 높이 52. 화면당 하나 |
| `SecondaryButtonStyle` | 옅은 면 버튼 |
| `IconButton` | 원형 아이콘 버튼(접근성 레이블 필수) |
| `Chip` | 선택 가능한 알약 모양(필터, 추천 질문) |
| `Tag` | 작은 상태 표시(최저가, 제휴, 샘플) |
| `SectionHeader` | 섹션 제목 + 오른쪽 동작 |
| `StateView` | 빈 상태·오류: 아이콘 + 제목 + 설명 + 다음 행동 버튼 |
| `LoadingView` | 무엇을 하는 중인지 문장으로 알려 주는 로딩 |
| `NoticeBanner` | 안내/주의(공급처 장애, 샘플 데이터, 추적 불가) |
| `ProductImage` | 정사각 상품 이미지, 없으면 상자 아이콘 |
| `ProductRow` / `ProductTile` | 목록용 / 가로 스크롤용 상품 카드 |
| `FlowLayout` | 줄바꿈되는 칩 배치 |

## 상태 표현 규칙

모든 화면은 네 가지 상태를 갖는다.

- **로딩** — 스피너 + 지금 하는 일("판매처에서 상품을 찾고 있어요").
- **오류** — 무슨 일이 있었는지 + "다시 시도". 원인이 네트워크인지 서버인지 구분한다.
- **빈 상태** — 왜 비었는지 + 다음에 할 일. '공급처 미연결'과 '검색 결과 없음'을 구분한다.
- **부분 성공** — 결과는 보여 주고 상단에 주의 배너로 빠진 부분을 알린다.

## 정직성 표시

| 상황 | 표시 |
|---|---|
| 가격 | 항상 출처(판매처)와 확인 시각을 함께 |
| 가격·배송비 모름 | "가격 확인 불가", "배송비 판매처 확인" (0원으로 쓰지 않음) |
| 제휴 링크 | '제휴' 태그 + 구매 버튼 바로 위 고지 문구 |
| AI 가 쓴 문장 | "판매처가 제공한 상품 정보를 바탕으로 AI 가 작성했어요. 실제 사용 후기가 아니에요." |
| 샘플 데이터 | '샘플' 태그, 주의 배너, 구매 버튼 비활성 |
| 가격 추적 불가 | 알림 설정 화면과 상세 하단에 사유 표시 |

## 접근성

- Dynamic Type 전 구간 대응(글자가 커지면 줄바꿈, 고정 높이 대신 최소 높이).
- 아이콘만 있는 버튼에 VoiceOver 레이블. 장식 이미지는 숨김.
- 색만으로 의미를 전달하지 않는다(가격 변화는 "내림/오름" 글자 병기).
- 다크 모드 전 화면 대응(모든 색이 동적 토큰).

## 움직임

짧고 목적이 있는 것만: 버튼 눌림(0.15초), 토스트 등장(0.2초), 채팅 스크롤(0.25초), 관심 저장·비교 담기 시 가벼운 햅틱.
