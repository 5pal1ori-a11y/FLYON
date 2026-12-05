# Next AI (iOS, SwiftUI)

요청을 이해하고, 계획을 세우고, 도구를 써서 실행한 뒤 결과를 검증해 전하는 AI 에이전트 앱. iOS 17+, SwiftUI.

## 구조

- `NextAI/App` : 진입점(`NextAIApp.swift`), 상태·실행 흐름(`AppModel.swift`), 기기 저장(`Store.swift`)
- `NextAI/Models` : 대화, 작업 기록(`TaskRun`), 첨부 파일, 기억, 승인 요청
- `NextAI/Services` : 서버 호출·SSE(`AgentAPI.swift`), 캘린더·미리알림(`DeviceTools.swift`), 파일 글자 추출(`FileExtractor.swift`), 음성(`Voice.swift`)
- `NextAI/Design` : 디자인 시스템(`Theme.swift`), 마크다운·표 표시(`MarkdownView.swift`)
- `NextAI/Features` : 온보딩, 메인(대화·작업 진행·승인·음성), 작업 기록, 기억, 설정
- `server/` : 에이전트 서버 (Cloudflare Workers + Workers AI). 앱에는 AI 키가 없다
- `docs/01-사전분석-보고서.md` : 제품 방향, 위험, 자체 모델 로드맵, 전체 아키텍처

## 동작 방식

1. 앱이 메시지, 첨부 파일에서 꺼낸 글자, 기억을 `POST /v1/agent` 로 보낸다.
2. 서버가 **계획**(의도 파악, 작업 제목, 단계)을 세우고, 모델이 도구를 부르는 대로 **실행**한다.
   서버 도구(계산, 표 통계, 위키백과 검색, 웹 페이지 읽기)는 서버가 바로 실행한다.
3. 기기 도구(캘린더, 미리알림, 기억 저장)가 필요하면 서버는 진행 상태를 돌려주고 멈춘다.
   앱이 실행하고 결과를 다시 보내면 이어서 진행한다. 데이터를 바꾸는 도구는 **승인 화면**을 거친다.
4. 도구나 파일을 쓴 작업은 **검증**한다. 근거와 다른 내용이 있으면 고쳐 쓰고, 읽지 않은 주소가 답에 있으면 경고한다.
5. 진행 상황은 SSE 이벤트(`plan`, `step`, `device_tools`, `answer`, `error`, `usage`, `done`)로 앱에 전달된다.

- **저장**: 대화·작업 기록·기억은 기기 안 파일에만 저장한다(파일 보호 적용). 서버는 하루 사용 횟수(임의 식별자의 해시)만 저장한다.
- **모델**: `server/src/provider.js` 한 곳에서 고른다. 지금은 Workers AI 의 공개 가중치 모델 Qwen 3.8 (27B)이고, 실패하면 GLM 5.3, Mistral Small 3.1 순으로 넘어간다.
  다른 공급자나 자체 모델로 바꿀 때 에이전트 코드는 고치지 않는다. 모델을 바꾸면 `server/test/live.mjs` 로 한국어 과제를 다시 확인한다.
- **승인**: 어떤 도구가 승인이 필요한지는 앱의 `DeviceTools.approvalRequired` 가 정한다. 모델이나 서버 응답으로 건너뛸 수 없다.
- **한도**: 기기당 하루 30회, 서비스 전체 하루 3,000회, IP 당 분당 30회 (`server/src/index.js`, `wrangler.toml`).

## 빌드 · 배포

- 푸시하면 `Next AI build check` 가 서버 단위 테스트, 배포된 서버 점검, 앱 컴파일, 화면 캡처를 한다.
  로그와 스크린샷은 `ci-nextai-server`, `ci-nextai` 브랜치에 올라간다.
- TestFlight: Actions 탭 > `Next AI TestFlight` > Run workflow, 또는 `NextAI/RELEASE` 를 고쳐 푸시 (FLYON 앱 자리, 버전 13.0, 빌드 번호 170000+)
- 서버 테스트: `cd server && npm test`
- 서버 배포: `cd server && npx wrangler deploy` (D1 `nextai-db` 에 `schema.sql` 적용 필요)
- 실제 모델로 점검: `CF_ACCOUNT_ID=... CF_API_TOKEN=... node server/test/live.mjs`

## 지금 되는 것

- 다단계 작업 실행과 진행 화면(계획, 실행 단계, 사용 도구, 오류, 검증 결과), 중단, 다시 실행
- 문서 작성·요약·교정·재작성 (글로 답함)
- 파일 분석: PDF(스캔본은 글자 인식), DOCX, XLSX, CSV, TXT, 이미지 속 글자. 파일당 4만 자, 대화당 5개
- 계산(계산 엔진), 표 통계(합계·평균·중앙값 등)
- 위키백과 검색, 주소를 준 웹 페이지 읽기, 출처 표시
- 캘린더·미리알림 읽기와 승인 후 추가
- 기억: AI 제안 → 승인 후 저장, 직접 추가·수정·삭제
- 음성 입력, 답변 읽어 주기
- 작업 기록 검색·삭제, 전체 데이터 삭제

## 아직 없는 것 (화면에도 넣지 않았다)

- 일반 웹 검색 (검색 API 키 필요), 최신 뉴스·가격 확인
- 이미지 내용 이해 (지금은 글자 인식만)
- 로그인·기기 간 동기화, 구독·결제
- 이메일·클라우드 등 외부 서비스 연동, 일정·할 일의 수정·삭제
- 능동형 알림, 정기 브리핑, 푸시
- 결과물을 PDF·DOCX 파일로 내보내기
- HWP·PPT 파일
- 답변 글자 단위 스트리밍 (단계 진행만 실시간이고 답은 완성 후 한 번에 온다)
- 자체 미세조정 모델, 온디바이스 모델

## 출시 전 확인할 것

`docs/01-사전분석-보고서.md` 4-2 항목. 특히 "Next AI" 상표 선행 검색, 개인정보 처리방침·국외 이전 고지, 인공지능기본법 표시 의무, 사업자 요건.
