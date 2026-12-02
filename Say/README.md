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

## 아직 없는 것 (화면에도 넣지 않았다)

- 구독(SAY! PLUS) · 결제
- 회원가입 · 기기 간 동기화
- 다른 사용자와 겨루는 리그 순위 (지금은 내 주간 XP 로 등급만 정한다)
- 발음의 음소 단위 분석 (지금은 인식된 단어가 목표 문장과 얼마나 같은지로 판정한다)
- 테마 · 캐릭터 꾸미기 보상

출시 전 확인할 것은 `docs/LEGAL.md` 에 있다.
