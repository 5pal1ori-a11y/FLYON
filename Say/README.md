# SAY! (iOS, SwiftUI)

AI와 대화하듯 영어 말하기를 연습하는 앱. iOS 17+, SwiftUI. "Speak more. Worry less."

## 구조

- `Say/App` : 진입점(`SayApp.swift`), 상태·저장(`AppStore.swift`)
- `Say/Design/Theme.swift` : 디자인 시스템 (색, 글자, 모서리, 버튼, 공통 요소)
- `Say/Models` : 학습 콘텐츠(`Course.swift`), 문제 생성(`Exercise.swift`)
- `Say/Resources/course.txt` : 레벨 6개 · 챕터 12개 · 표현 144개. 이 파일만 고치면 콘텐츠가 바뀐다
- `Say/Services` : 음성 인식·읽어 주기(`Voice.swift`), AI 서버 호출·알림(`TutorAPI.swift`)
- `Say/Features` : 온보딩, 홈, 학습 경로·문제 풀이, AI 회화, 복습, 프로필
- `server/worker.js` : AI 튜터 서버 (Cloudflare Workers AI). 앱에는 AI 키가 없다

## 동작 방식

- **학습 기록**: 회원가입 없이 기기 안 파일에만 저장한다.
- **음성 인식 / 읽어 주기**: iOS 기본 기능(Speech, AVSpeechSynthesizer). 녹음 파일은 저장하지 않는다.
- **AI 회화**: 인식된 글자만 `server/worker.js` 로 보내고, 답장·한국어 해석·문장 교정·추천 답변을 받는다. 서버는 대화를 저장하지 않는다.

## 빌드 · 배포

- 푸시하면 `SAY! build check` 가 컴파일과 AI 서버 응답을 확인한다.
- TestFlight: Actions 탭 > `SAY! TestFlight` > Run workflow (FLYON 앱 자리, 버전 6.0, 빌드 번호 70000+)
- 서버 배포: `cd server && npx wrangler deploy` (계정에 Workers AI 가 켜져 있어야 한다)

## 기능

- **문제 유형 9가지**: 단어 뜻, 문장 이해, 듣기, 빈칸, 문장 배열, 영어로 쓰기(AI 채점), 따라 말하기, 질문에 직접 답하기(AI 채점), 틀렸던 문장 고치기
- **AI 회화 4가지 모드**: 상황별 10개, 자유 회화(주제 선택·직접 입력), 역할극(내가 직원·면접관), 발음 연습(단어별 표시)
- **대화 분석**: 회화가 끝나면 AI 가 문법·어휘·자연스러움 점수, 고칠 문장, 다음에 쓸 표현을 알려 준다
- **복습**: 약점 우선 복습, 영역별 수준, 단어장 플래시카드(복습 단계), 문법 유형 통계와 문장 고치기 연습
- **기록**: 주간 목표, 최근 학습 기록, 월별 학습 달력, 리그 등급, 배지
- **알림**: 매일 학습 알림, 연속 학습 지키기 알림 (모두 기기 안 로컬 알림, 기본 꺼짐)

- **계정**: Apple 로 로그인 → 기록 백업·다른 기기에서 이어 하기, 주간 리그 순위(상위 30명), 닉네임 신고, 계정 삭제. 서버는 Cloudflare D1 (`server/schema.sql`). 출시 전 할 일은 `docs/LEGAL.md` 0번
- **무한 연습**: 지금 레벨까지의 표현으로 10문제씩 끝없이 (AI·마이크 없이 동작)

서버 엔드포인트: `/account/login` `/account/sync` `/account/league` `/account/report` `/account/delete`, `/chat` `/define` `/report` `/grade` (모두 `server/worker.js`)

## 아직 없는 것 (화면에도 넣지 않았다)

- 친구 추가 · 메시지 · 응원 보내기 (`docs/LEGAL.md` 4번)
- 여러 기기 동시 로그인 (한 번에 한 기기만 로그인 상태가 유지된다)
- 구독(SAY! PLUS) · 결제
- 서버 푸시 알림 (지금은 로컬 알림만)
- 발음의 음소·억양 분석 (지금은 인식된 단어가 목표 문장과 얼마나 같은지로 판정한다)
- 회화 응답 속도 측정
- Android · PC 웹 · iPad 전용 화면 (이 프로젝트는 iPhone 용 SwiftUI 앱이다. 다른 플랫폼은 별도 프로젝트가 필요하다)

출시 전 확인할 것은 `docs/LEGAL.md` 에 있다.
