# AONE (iOS, SwiftUI)

말로 요청하면 AI가 일정·할 일·문서·메일 초안을 실제로 처리하는 개인 AI 에이전트 앱. iOS 17+, SwiftUI. "One AI. Everything Done."

## 구조

- `Aone/App` : 진입점(`AoneApp.swift`), 상태·저장(`AppStore.swift`), 스크린샷용 예시(`DebugShot.swift`)
- `Aone/Design/Theme.swift` : 디자인 시스템 (색, 글자, 버튼, 카드, 목록 행). 라이트·다크 모두 지원
- `Aone/Models/Models.swift` : 대화, 도구 호출, 문서, 기억, 자동화
- `Aone/Agent` : 에이전트 실행기(`AgentEngine.swift`), 도구 실행·승인 카드(`ToolExecutor.swift`)
- `Aone/Services` : AI 서버 호출(`AgentAPI.swift`), 캘린더·미리 알림·연락처·메일(`DeviceServices.swift`), 문서에서 글 꺼내기(`DocumentExtractor.swift`), 음성(`Voice.swift`), 자동화 알림(`Notifier.swift`)
- `Aone/Features` : 채팅, 문서, 자동화, 연결, 설정
- `server/worker.js` : AI 서버 (Cloudflare Workers AI). 앱에는 AI 키가 없다

## 동작 방식

1. 앱이 대화를 `server/worker.js` 의 `/v1/chat` 으로 보낸다.
2. 서버의 모델이 답을 쓰거나 도구를 고른다. 답은 SSE 로 흘러온다.
3. 도구는 **기기에서** 실행한다. 무언가를 바꾸거나 내보내는 도구는 승인 카드에서 승인한 뒤에만 실행한다.
4. 실제 실행 결과(성공·거부·오류)를 서버로 돌려보내고, 모델이 그 결과로 최종 답을 쓴다. 최대 6단계.

실행하지 않은 일을 했다고 말하지 않도록, 도구 결과는 기기가 실제로 실행한 결과만 기록한다.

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

- 푸시하면 `AONE build check` 가 컴파일과 AI 서버 응답(도구 호출, 승인 거부, 문서 속 지시 무시)을 확인한다.
- 화면 확인: `AONE screenshots` (결과는 `aone-screenshots` 브랜치)
- TestFlight: Actions 탭 > `AONE TestFlight` > Run workflow (FLYON 앱 자리, 버전 7.0, 빌드 번호 80000+)
- 서버 배포: `cd server && npx wrangler deploy` (계정에 Workers AI 가 켜져 있어야 한다)

## 아직 없는 것 (화면에도 "준비 중"으로만 표시한다)

| 기획서 항목 | 상태 | 필요한 것 |
| --- | --- | --- |
| AI 가 직접 전화해 대화 | 없음. 전화 앱 열기만 됨 | 전화 발신 서비스 계약·발신번호 등록, 실시간 음성 서버, 법적 검토 (`docs/LEGAL.md` 3번) |
| Gmail · Google Calendar · Drive · Contacts | 없음. iPhone 기본 캘린더·연락처·메일 앱을 통해서만 | Google OAuth 클라이언트, 인증 심사·보안 평가, 토큰 보관 서버 |
| Microsoft 365 · Notion · Slack · Dropbox · GitHub 등 | 없음 | 서비스별 OAuth 등록과 서버 |
| 웹 검색 | 없음 | 검색 API 계약 |
| 회원가입 · 기기 간 동기화 · 구독 결제 | 없음 | 개인정보 수집이 되므로 `docs/LEGAL.md` 4번을 먼저 확인 |
| 이미지 내용 이해 | 글자 인식만 | 시각 모델 연동 |
| 벡터 검색(RAG) | 키워드 검색 + 부분 읽기 | 임베딩 저장소 |
| 앱이 꺼진 상태의 자동 실행 | 알림을 눌러야 실행 | 서버 쪽 실행기와 계정 |

출시 전 확인할 것은 `docs/LEGAL.md` 에 있다.
