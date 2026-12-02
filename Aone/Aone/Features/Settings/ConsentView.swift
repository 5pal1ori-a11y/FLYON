import SwiftUI

/// 처음 실행할 때 한 번 보여 주는 안내와 동의.
/// 처리 방식과 한계를 알리고 시작한다.
struct ConsentView: View {
    @EnvironmentObject private var store: AppStore

    private struct Point: Identifiable {
        let symbol: String
        let title: String
        let text: String
        var id: String { title }
    }

    private let points = [
        Point(symbol: "cpu", title: "모든 처리는 이 iPhone 안에서 해요",
              text: "요청을 이해하고 문서를 분석하는 AONE 엔진이 기기 안에서 돌아가요. 입력한 글과 문서를 외부 AI나 서버로 보내지 않아요."),
        Point(symbol: "iphone", title: "기록은 이 iPhone에만 저장돼요",
              text: "대화, 문서, 기억, 자동화는 기기 안에만 저장되고 설정에서 언제든 모두 지울 수 있어요. 회원가입은 없어요."),
        Point(symbol: "checkmark.shield", title: "실행 전에 먼저 물어봐요",
              text: "일정·할 일 추가, 메일 작성, 전화 앱 열기처럼 무언가를 바꾸는 작업은 승인하신 뒤에만 실행합니다."),
        Point(symbol: "exclamationmark.bubble", title: "정해진 요청만 이해해요",
              text: "AONE 엔진은 언어 모델이 아니라서 일반 지식 질문이나 자유 대화는 못 해요. 요청을 잘못 이해할 수도 있으니 승인 카드의 내용을 꼭 확인해 주세요."),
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
                Button("확인하고 시작하기") { store.settings.consented = true }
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
