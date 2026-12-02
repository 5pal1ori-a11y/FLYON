import SwiftUI

/// 처음 실행할 때 한 번 보여 주는 안내와 동의.
/// 요청 내용이 외부 AI 서버로 전송된다는 점을 알리고 동의를 받는다. (App Store 심사 지침 5.1.2)
struct ConsentView: View {
    @EnvironmentObject private var store: AppStore

    private struct Point: Identifiable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    private let points = [
        Point(symbol: "arrow.up.right.circle", title: "요청은 AI 서버로 전송돼요",
              text: "입력한 글, 첨부한 문서의 글, 작업에 필요한 일정·연락처 검색 결과가 답을 만들기 위해 AI 서버(Cloudflare Workers AI, 국외)로 전송됩니다. 서버에 저장하지는 않아요."),
        Point(symbol: "iphone", title: "기록은 이 iPhone에만 저장돼요",
              text: "대화, 문서, 기억, 자동화는 기기 안에만 저장되고 설정에서 언제든 모두 지울 수 있어요. 회원가입은 없어요."),
        Point(symbol: "checkmark.shield", title: "실행 전에 먼저 물어봐요",
              text: "일정·할 일 추가, 메일 작성, 전화 앱 열기처럼 무언가를 바꾸는 작업은 승인하신 뒤에만 실행합니다."),
        Point(symbol: "exclamationmark.bubble", title: "AI의 답은 틀릴 수 있어요",
              text: "중요한 내용은 직접 확인해 주세요. 주민등록번호, 비밀번호, 카드 번호 같은 민감한 정보는 입력하지 마세요."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        LogoMark(size: 40)
                        Text("AONE").font(.system(size: 30, weight: .semibold)).tracking(2).foregroundStyle(Theme.ink)
                        Text("One AI. Everything Done.").font(.aoneCallout).foregroundStyle(Theme.secondary)
                    }
                    .padding(.top, 48)

                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(points) { point in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: point.symbol).font(.system(size: 20)).foregroundStyle(Theme.ink).frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(point.title).font(.aoneHeadline).foregroundStyle(Theme.ink)
                                    Text(point.text).font(.aoneCallout).foregroundStyle(Theme.secondary).lineSpacing(3)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, 24)
            }
            VStack(spacing: 10) {
                Button("동의하고 시작하기") { store.settings.consented = true }
                    .buttonStyle(PrimaryButtonStyle())
                Text("만 14세 미만은 보호자와 함께 확인한 뒤 사용해 주세요.")
                    .font(.aoneCaption)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 12)
        }
        .aoneScreen()
    }
}
