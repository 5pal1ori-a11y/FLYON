import SwiftUI

/// 앱 안에서 보여주는 약관 문서.
///
/// ⚠️ 아래 문안은 "서버로 개인정보를 보내지 않는" Phase 1 구조에 맞춘 초안이다.
/// 출시 전 운영자 이름·연락처를 채우고, 기능(푸시 알림·서버·분석 도구 등)이 추가되면
/// 반드시 내용을 함께 고친다. (docs/LEGAL.md 참고)
enum LegalDocument {
    case privacy, terms

    var title: String {
        self == .privacy ? "개인정보 처리방침" : "서비스 이용약관"
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .privacy:
            return [
                ("수집하는 개인정보",
                 "스쿨데이는 회원가입이 없으며, 이름·연락처 등 개인을 알아볼 수 있는 정보를 수집하지 않습니다."),
                ("기기에만 저장하는 정보",
                 "학교, 학년, 반, 번호(선택), 화면 설정은 사용 중인 기기에만 저장되며 외부 서버로 전송되지 않습니다. 앱을 삭제하면 함께 삭제됩니다."),
                ("학교 정보 조회",
                 "급식·시간표·학사일정을 불러오기 위해 학교 코드, 학년, 반 정보를 나이스 교육정보 개방 포털 조회 요청에 사용합니다. 이 요청에는 개인을 식별하는 정보가 포함되지 않습니다."),
                ("제3자 제공 및 광고",
                 "개인정보를 제3자에게 제공하지 않으며, 광고 및 행동 분석 도구를 사용하지 않습니다."),
                ("변경 안내",
                 "기능이 추가되어 처리하는 정보가 달라지면 이 방침을 고치고 앱에서 안내합니다."),
            ]
        case .terms:
            return [
                ("서비스 내용",
                 "스쿨데이는 학교가 나이스에 등록한 급식, 시간표, 학사일정 정보를 보기 쉽게 보여주는 앱입니다."),
                ("정보의 정확성",
                 "표시되는 정보는 나이스 교육정보 개방 포털의 공공데이터이며, 학교 사정에 따라 실제와 다를 수 있습니다. 중요한 일정과 알레르기 정보는 학교 안내를 함께 확인해 주세요."),
                ("수업 시간 표시",
                 "교시별 시작·종료 시각은 사용자가 설정한 값으로 계산한 것이며 학교가 제공한 정보가 아닙니다."),
                ("서비스 변경",
                 "공공데이터 제공 방식이 바뀌거나 운영상 필요한 경우 서비스 내용이 변경되거나 중단될 수 있습니다."),
            ]
        }
    }
}

struct LegalDocumentView: View {
    let document: LegalDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SDSpace.xl) {
                ForEach(Array(document.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: SDSpace.s) {
                        Text(section.heading)
                            .font(.sdCardTitle)
                            .foregroundStyle(Color.sdText)
                        Text(section.body)
                            .font(.sdBody)
                            .foregroundStyle(Color.sdText)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("출처: \(AppInfo.dataSource)")
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
            }
            .padding(SDSpace.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.sdBackground)
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
