# AONE (iOS, SwiftUI)

말로 요청하면 일정·할 일·문서·메일 초안을 실제로 처리하는 개인 에이전트 앱. iOS 17+, SwiftUI. "One AI. Everything Done."

**외부 AI 를 쓰지 않는다.** 요청을 이해하는 엔진(`Aone/Brain`)을 직접 만들어 앱 안에 넣었다. 서버도, API 키도, 사용료도 없고 입력한 내용이 기기 밖으로 나가지 않는다. 대신 언어 모델이 아니라서 정해진 종류의 요청만 이해한다.

## 구조

- `Aone/Brain` : AONE 엔진. Foundation 만 쓰는 순수 Swift 코드
  - `Brain.swift` : 문장을 요청 단위로 나누고, 규칙으로 분류하고, 필요한 도구를 순서대로 고르고, 실제 결과로 답을 쓴다
  - `KoreanDate.swift` : 한국어 날짜·시간 해석 ("내일 오후 3시", "다음 주 금요일", "2시간 뒤", "이번 달")
  - `TextAnalysis.swift` : 문서 요약(TF-IDF 로 중요한 문장 고르기), 질문과 관련된 문장 찾기, 표의 합계·평균, 계약서 주의 표현 찾기, 계산기
- `BrainTests/main.swift` : 엔진 시험. 리눅스에서도 돈다 (`AONE build check` 의 engine 작업)
- `Aone/Agent` : 실행기(`AgentEngine.swift`), 도구 실행·승인 카드(`ToolExecutor.swift`)
- `Aone/Services` : 캘린더·미리 알림·연락처·메일(`DeviceServices.swift`), 문서에서 글 꺼내기(`DocumentExtractor.swift`), 음성(`Voice.swift`), 자동화 알림(`Notifier.swift`)
- `Aone/App`, `Aone/Design`, `Aone/Models`, `Aone/Features` : 진입점·저장, 디자인 시스템, 데이터, 화면(채팅·문서·자동화·연결·설정)

## 동작 방식

1. 엔진이 마지막 요청을 읽고 무엇을 원하는지 분류한다. 한 문장에 요청이 여러 개면 나눠서 순서대로 처리한다.
2. 필요한 도구를 고른다. 무언가를 바꾸거나 내보내는 도구는 승인 카드에서 승인한 뒤에만 실행한다.
3. 도구는 기기에서 실행하고, 실제 실행 결과(성공·거부·오류)만 가지고 답을 쓴다. 최대 12단계.

엔진은 사용자가 직접 쓴 문장에서만 요청을 읽는다. 문서 안의 글은 분석 대상일 뿐 요청으로 읽지 않으므로, 문서 속에 숨긴 지시가 도구를 실행시키지 못한다.

이해하는 요청: 일정 조회·추가, 할 일 조회·추가, "…라고 알려 줘" 알림, 연락처 찾기, 메일 초안, 전화 앱 열기, 문서 요약·질문·표 계산·주의 표현 찾기·보고서 문서 만들기, 회의 준비 문서, 문서 검색, 기억하기·기억 찾기, 반복 자동화, 날짜·계산, 인사·도움말.

| 도구 | 하는 일 | 승인 |
| --- | --- | --- |
| `list_calendar_events` / `create_calendar_event` | iPhone 캘린더 조회 / 일정 추가 (EventKit) | 추가만 |
| `list_reminders` / `create_reminder` | 미리 알림 조회 / 할 일 추가 | 추가만 |
| `search_contacts` | 연락처에서 전화번호·이메일 찾기 | - |
| `compose_email` | 메일 작성 화면 열기. 보내기는 사용자가 누른다 | 필요 |
| `open_dialer` | 전화 앱 열기. 통화는 사용자가 한다 | 필요 |
| `search_documents` / `read_document` / `create_document` | 문서 보관함 검색·읽기·작성 | - |
| `save_memory` | 사용자 선호 기억 | - |
| `create_automation` | 반복 작업 등록 (로컬 알림) | 필요 |

- **기록**: 대화·문서·기억·자동화는 기기 안 파일(`aone-data.json`, 파일 보호 적용)에만 저장한다. 회원가입 없음.
- **문서**: PDF(스캔본은 글자 인식), Word(docx), Excel(xlsx), CSV, TXT, MD, 이미지(글자 인식)에서 글을 꺼내 보관한다. 원본 파일은 보관하지 않는다.
- **음성**: iOS 기본 음성 인식(ko-KR)과 읽어 주기. 녹음 파일은 저장하지 않는다.
- **자동화**: 정해진 시간에 로컬 알림을 보내고, 알림을 누르면 새 대화에서 그 작업을 실행한다. (iOS 는 앱이 꺼진 상태의 임의 실행을 허용하지 않는다)

## 빌드 · 배포

- 푸시하면 `AONE build check` 가 엔진 시험과 컴파일을 확인한다.
- 화면 확인: `AONE screenshots` (결과는 `aone-screenshots` 브랜치)
- TestFlight: Actions 탭 > `AONE TestFlight` > Run workflow, 또는 `Aone/TESTFLIGHT` 파일을 고쳐 올린다 (FLYON 앱 자리, 버전 7.0, 빌드 번호 80000+)

## 못 하는 것 (화면에도 "준비 중"으로만 표시한다)

| 항목 | 상태 | 필요한 것 |
| --- | --- | --- |
| 일반 지식 질문, 자유 대화, 글 짓기, 번역 | 못 함. 모르는 요청은 모른다고 답한다 | 언어 모델 (외부 AI 서비스 또는 iPhone 내장 모델) |
| 문서를 읽고 새 문장으로 요약 | 원문에서 문장을 골라 보여 주는 방식만 | 언어 모델 |
| AI 가 직접 전화해 대화 | 없음. 전화 앱 열기만 됨 | 전화 발신 서비스 계약·발신번호 등록, 실시간 음성 서버, 법적 검토 (`docs/LEGAL.md` 3번) |
| Gmail · Google Calendar · Drive · Contacts | 없음. iPhone 기본 캘린더·연락처·메일 앱을 통해서만 | Google OAuth 클라이언트, 인증 심사·보안 평가, 토큰 보관 서버 |
| Microsoft 365 · Notion · Slack 등 | 없음 | 서비스별 OAuth 등록과 서버 |
| 웹 검색 | 없음 | 검색 API 계약 |
| 회원가입 · 기기 간 동기화 · 구독 결제 | 없음 | 개인정보 수집이 되므로 `docs/LEGAL.md` 4번을 먼저 확인 |
| 이미지 내용 이해 | 글자 인식만 | 시각 모델 |
| 앱이 꺼진 상태의 자동 실행 | 알림을 눌러야 실행 | 서버 쪽 실행기와 계정 |

처음에는 Cloudflare Workers AI 를 부르는 서버(`server/worker.js`)를 썼으나, 외부 AI 를 쓰지 않기로 하면서 지웠다. (git 기록에 남아 있다)

출시 전 확인할 것은 `docs/LEGAL.md` 에 있다.
