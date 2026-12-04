import SwiftUI

/// 앱 안내문. 온보딩과 설정에서 같은 글을 쓴다. 실제 동작과 다르게 쓰지 않는다.
enum Notice {
    static let dataItems: [(String, String)] = [
        ("AI 가 만든 결과입니다", "답변과 문서는 인공지능이 생성합니다. 틀린 내용이 있을 수 있으니 중요한 결정 전에는 직접 확인해 주세요. 의료·법률·투자 판단을 대신하지 않습니다."),
        ("서버로 보내는 것", "입력한 메시지, 첨부 파일에서 꺼낸 글자, 저장한 기억, 그리고 연결을 켠 경우 AI 가 조회한 일정·할 일이 답변을 만들기 위해 서버(Cloudflare, 국외 서버 포함)로 전송됩니다. DOCX·XLSX 는 글자를 꺼내기 위해 파일 자체가 전송됩니다."),
        ("서버에 저장하지 않는 것", "서버는 대화, 파일, 기억을 저장하지 않으며 모델 학습에 쓰지 않습니다. 저장하는 것은 하루 사용 횟수(임의 식별자의 해시와 횟수)뿐입니다."),
        ("기기에 저장하는 것", "대화, 작업 기록, 기억은 이 iPhone 안에만 저장됩니다. 설정에서 언제든 지울 수 있고, 앱을 지우면 함께 사라집니다."),
        ("승인 없이는 바꾸지 않습니다", "일정·할 일 추가, 기억 저장처럼 데이터를 바꾸는 일은 내용을 보여 드리고 승인받은 뒤에만 실행합니다."),
        ("입력에 주의해 주세요", "주민등록번호, 계좌·카드 번호, 비밀번호, 건강 정보 같은 민감한 정보와 다른 사람의 개인정보는 입력하지 않는 것을 권합니다."),
    ]

    static let unsupported: [(String, String)] = [
        ("일반 웹 검색", "지금은 위키백과 검색과, 주소를 알려 준 웹 페이지 읽기만 할 수 있습니다. 최신 뉴스·가격·실시간 정보는 확인하지 못합니다."),
        ("이미지 내용 이해", "이미지와 스캔 문서에서는 글자만 읽습니다. 사진 속 장면이나 사물을 설명하지는 못합니다."),
        ("이메일·클라우드 연동", "이메일 발송, Gmail·드라이브 같은 외부 서비스 연결은 아직 없습니다. 초안 작성까지만 합니다."),
        ("HWP, PPT 파일", "PDF, DOCX, XLSX, CSV, TXT, 이미지만 읽습니다."),
        ("로그인·기기 간 동기화", "계정이 없어 기록이 다른 기기로 옮겨지지 않습니다."),
        ("구독·결제", "유료 요금제는 아직 없습니다. 하루 사용 횟수 제한만 있습니다."),
        ("먼저 알려 주는 알림", "일정 알림이나 정기 브리핑 같은 능동형 기능은 아직 없습니다."),
        ("결과물 파일 저장", "답변을 PDF·DOCX 파일로 내보내지 못합니다. 복사와 공유만 됩니다."),
    ]
}

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var page = 0
    @State private var isAdult14 = false
    @State private var agreed = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: intro
                case 1: howItWorks
                default: consent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)

            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule()
                            .fill(index == page ? Theme.ink : Theme.surfaceStrong)
                            .frame(width: index == page ? 18 : 6, height: 6)
                    }
                }
                Button(page < 2 ? "다음" : "시작하기") {
                    if page < 2 {
                        withAnimation(.easeInOut(duration: 0.2)) { page += 1 }
                    } else {
                        model.onboarded = true
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(page == 2 && !(isAdult14 && agreed))

                Button("이전") {
                    withAnimation(.easeInOut(duration: 0.2)) { page -= 1 }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
                .opacity(page == 0 ? 0 : 1)
                .disabled(page == 0)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            if let start = DebugShot.onboardingPage { page = start }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image("Wordmark")
                .resizable()
                .scaledToFit()
                .frame(height: 30)
                .foregroundStyle(Theme.ink)
            Text("말하면,\n끝까지 해냅니다.")
                .font(.system(size: 34, weight: .bold))
                .lineSpacing(4)
                .padding(.top, 36)
            Text("요청을 이해하고, 계획을 세우고, 도구를 써서 실행한 뒤 결과를 검증해 전해 드리는 AI 비서입니다.")
                .font(.body)
                .foregroundStyle(Theme.muted)
                .lineSpacing(5)
                .padding(.top, 16)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("이렇게 일합니다")
                .font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 26) {
                feature("doc.text.magnifyingglass", "파일을 읽고 정리합니다", "PDF, 워드, 엑셀, 사진 속 글자를 읽어 요약하고 표로 만듭니다.")
                feature("function", "계산은 실제로 합니다", "숫자는 어림하지 않고 계산 엔진으로 구한 뒤 답과 대조합니다.")
                feature("calendar.badge.checkmark", "일정과 할 일을 다룹니다", "캘린더와 미리알림을 확인하고, 승인하신 것만 추가합니다.")
                feature("checkmark.shield", "과정을 숨기지 않습니다", "어떤 단계를 거쳤는지, 무엇이 실패했는지 그대로 보여 드립니다.")
            }
            .padding(.top, 32)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body.weight(.semibold))
                Text(body).font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("시작하기 전에")
                .font(.title2.weight(.bold))
                .padding(.top, 28)
                .padding(.horizontal, 28)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(Notice.dataItems.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.0).font(.subheadline.weight(.semibold))
                            Text(item.1).font(.footnote).foregroundStyle(Theme.muted).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
            }
            VStack(spacing: 4) {
                Rectangle().fill(Theme.line).frame(height: 1)
                checkRow("만 14세 이상입니다", isOn: $isAdult14)
                checkRow("위 안내를 확인했고, 입력 내용이 답변 생성을 위해 국외 서버로 전송되는 데 동의합니다", isOn: $agreed)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 8)
        }
    }

    private func checkRow(_ text: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isOn.wrappedValue ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundStyle(isOn.wrappedValue ? Theme.ink : Theme.faint)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }
}
