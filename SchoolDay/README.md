# 스쿨데이 (SchoolDay)

오늘의 급식부터 시간표, 학교 일정까지 한눈에 확인하는 학교생활 iOS 앱.
SwiftUI · MVVM · Swift Concurrency · iOS 17 이상.

## 실행 방법

Xcode 16 이상이 설치된 Mac에서:

```bash
brew install xcodegen
```

```bash
cd SchoolDay && xcodegen generate
```

```bash
open SchoolDay.xcodeproj
```

`.xcodeproj`와 `Info.plist`는 `project.yml`에서 만들어지므로 저장소에 넣지 않는다.
실기기에서 돌리려면 Xcode의 Signing & Capabilities에서 Team을 고르고, 번들 ID(`com.schoolday.app`)를 본인 것으로 바꾼다.

## NEIS 인증키와 프록시 (출시 전 필수)

앱 소스에는 인증키를 넣지 않는다. 앱은 `NEIS_BASE_URL`(project.yml)로만 요청한다.

| 상태 | NEIS_BASE_URL | 동작 |
| --- | --- | --- |
| 지금 기본값 | `https://open.neis.go.kr/hub` | 키 없는 샘플 호출. **요청당 5건까지만** 내려와 시간표·급식·일정이 일부만 보이고, 앱에 "일부 정보만 불러올 수 있어요" 안내가 뜬다. |
| 출시용 | `https://<worker 주소>/hub` | `server/worker.js` 프록시가 키를 붙여 전체 데이터를 내려준다. |

프록시 배포 순서:

1. [나이스 교육정보 개방 포털](https://open.neis.go.kr)에서 인증키를 발급받는다.
2. `server/` 폴더에서 `npx wrangler secret put NEIS_KEY` 로 키를 등록한다. (코드·저장소에 적지 않는다)
3. `npx wrangler deploy` 로 배포하고, 나온 주소를 `project.yml`의 `NEIS_BASE_URL`에 `/hub`를 붙여 넣는다.
4. `xcodegen generate` 를 다시 실행한다.

## 구조

```
SchoolDay/
  App/            앱 진입점, 전역 상태(AppState), 탭
  DesignSystem/   색 · 간격 · 글자 토큰(Theme), 공용 컴포넌트(Components)
  Models/         School, Meal, TimetableEntry, SchoolEvent, 날짜 계산(SDCalendar)
  Services/       NEISClient(통신) → SchoolRepository(캐시 정책) → DiskCache
  Features/       Onboarding · Home · Timetable · Meal · Schedule · My  (View + ViewModel)
  Resources/      Assets, PrivacyInfo.xcprivacy
server/           NEIS 프록시 (Cloudflare Workers)
docs/LEGAL.md     출시 전 법적 점검 사항
```

## 데이터 원칙

- 화면에 나오는 급식·시간표·학사일정·학교 정보는 모두 NEIS 실제 응답이다. 데이터가 없으면 "등록된 … 정보가 없어요"를 보여주고 임의로 만들지 않는다.
- **교시별 시작·종료 시각은 NEIS가 제공하지 않는다.** MY → 수업 시간 설정에서 사용자가 정한 값으로 계산하며, 화면에도 그렇게 안내한다.
- 음식 사진은 NEIS에 없어 사용하지 않는다.
- 일정의 색 구분(시험·방학 등)은 NEIS `SBTR_DD_SC_NM` 값과 행사명 키워드로 판단한다.
- 캐시: 급식 6시간, 시간표 3시간, 학사일정 24시간. 네트워크가 끊기면 마지막 저장본을 보여주고 안내한다.

## 사용하는 NEIS 서비스 (2026-11 실제 응답으로 확인)

| 서비스 | 용도 | 주요 필드 |
| --- | --- | --- |
| `schoolInfo` | 학교 검색 | `ATPT_OFCDC_SC_CODE`, `SD_SCHUL_CODE`, `SCHUL_NM`, `SCHUL_KND_SC_NM`, `ORG_RDNMA` |
| `classInfo` | 반 목록 | `GRADE`, `CLASS_NM` |
| `mealServiceDietInfo` | 급식 | `MMEAL_SC_CODE`, `MLSV_YMD`, `DDISH_NM`, `CAL_INFO`, `ORPLC_INFO`, `NTR_INFO` |
| `elsTimetable` / `misTimetable` / `hisTimetable` | 초·중·고 시간표 | `ALL_TI_YMD`, `PERIO`, `ITRT_CNTNT` |
| `SchoolSchedule` | 학사일정 | `AA_YMD`, `EVENT_NM`, `SBTR_DD_SC_NM`, 학년별 `*_GRADE_EVENT_YN` |

## 진행 상황

**Phase 1** — 학교 검색·등록, 홈, 시간표(주간·요일별·주 이동·현재 교시 강조), 급식(일간·주간), 학사일정(월간 달력), MY(학생 정보 수정·학교 변경·화면 모드·수업 시간 설정·데이터 새로고침·약관).

**Phase 2** — 시간표 직접 수정(과목·메모·색, 교시 추가, 초기화)과 공유 이미지, 급식 좋아하는/싫어하는 메뉴 표시와 공유, 일정 직접 등록·삭제, 로컬 알림(아침 시간표·급식·내 일정, 저녁 내일 시간표·시험·행사), 딥링크(`schoolday://home|timetable|meal|schedule|my`).

**아직 없는 것** — 홈 화면 위젯, 급식 만족도 평가, 앱 테마, 학교생활 통계. 위젯은 앱과 데이터를 나누려면 App Group과 위젯 전용 번들 ID·프로파일이 필요해 다음 단계로 미뤘다. 동작하지 않는 버튼을 두지 않기 위해 해당 메뉴는 화면에서 뺐다.

## 빌드 · 배포 (이 저장소)

- 버전 **5.0**. FLYON 앱 레코드(`com.flight.flyon`)의 TestFlight 자리를 다른 앱들과 함께 쓴다. App Store에 정식 출시할 때는 스쿨데이 전용 번들 ID와 앱 레코드가 필요하다.
- `.github/workflows/schoolday-build-check.yml` — `SchoolDay/**` 가 바뀌면 시뮬레이터용으로 컴파일만 확인한다.
- `.github/workflows/testflight-schoolday.yml` — Actions 탭에서 수동 실행. 빌드 번호는 `60000 + 실행 번호`.
- `NEIS_BASE_URL` 기본값은 키 없는 샘플 호출이다. 프록시를 배포하기 전까지 TestFlight 빌드에서도 요청당 5건만 보인다.
