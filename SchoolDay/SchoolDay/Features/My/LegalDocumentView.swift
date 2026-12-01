import SwiftUI

/// 앱 안에서 보여주는 약관 문서.
///
/// ⚠️ 아래 문안은 "서버로 개인정보를 보내지 않는" Phase 1 구조에 맞춘 초안이다.
/// 출시 전 운영자 이름·연락처를 채우고, 기능(푸시 알림·서버·분석 도구 등)이 추가되면
/// 반드시 내용을 함께 고친다. (docs/LEGAL.md 참고)
enum LegalDocument {
    case privacy, terms, community

    var title: String {
        switch self {
        case .privacy: return "개인정보 처리방침"
        case .terms: return "서비스 이용약관"
        case .community: return "커뮤니티 규칙"
        }
    }

    private var contact: String {
        AppInfo.supportEmail.map { "문의와 신고는 \($0) 로 보낼 수 있습니다." }
            ?? "문의와 신고는 App Store의 스쿨데이 페이지에 있는 개발자 연락처로 보낼 수 있습니다."
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .privacy:
            return [
                ("급식 · 시간표 · 학사 일정 기능",
                 "이 기능들은 회원가입 없이 쓸 수 있고, 개인을 알아볼 수 있는 정보를 수집하지 않습니다. 학교, 학년, 반, 번호(선택), 화면 설정, 직접 입력한 시간표·일정·메뉴 표시는 사용 중인 기기에만 저장되며 앱을 삭제하면 함께 삭제됩니다."),
                ("학교 정보 조회",
                 "급식·시간표·학사 일정을 불러오기 위해 학교 코드, 학년, 반 정보를 나이스 교육정보 개방 포털 조회 요청에 사용합니다. 이 요청에는 개인을 식별하는 정보가 포함되지 않습니다."),
                ("커뮤니티를 이용할 때 수집하는 정보",
                 "커뮤니티는 만 14세 이상이 Apple 로그인으로 가입한 경우에만 이용할 수 있으며, 이때 다음 정보를 서버에 저장합니다.\n· Apple 계정 식별값을 되돌릴 수 없게 바꾼 값(해시)\n· 닉네임\n· 등록한 학교와 학교급\n· 작성한 글과 댓글, 추천, 신고, 차단 기록\n이름, 이메일, 전화번호, 생년월일, 사진은 수집하지 않습니다. 생년월일은 만 14세 이상인지 기기에서 확인하는 데만 쓰고 저장하거나 전송하지 않습니다."),
                ("이용 목적과 보관 기간",
                 "수집한 정보는 커뮤니티 운영(글 표시, 신고 처리, 이용 제한)에만 사용합니다. 탈퇴하면 위 정보와 작성한 글·댓글을 지체 없이 삭제합니다. 탈퇴는 MY > 커뮤니티에서 할 수 있습니다."),
                ("처리 위탁과 국외 이전",
                 "커뮤니티 데이터는 클라우드 데이터베이스 서비스(Supabase)에 보관하며, 서버가 국외에 있을 수 있습니다."),
                ("제3자 제공 및 광고",
                 "법령에 따른 요청이 있는 경우를 제외하고 개인정보를 제3자에게 제공하지 않으며, 광고 및 행동 분석 도구를 사용하지 않습니다."),
                ("만 14세 미만",
                 "만 14세 미만은 커뮤니티에 가입할 수 없으며, 그 밖의 기능은 개인정보 수집 없이 이용할 수 있습니다."),
                ("문의", contact),
            ]
        case .terms:
            return [
                ("서비스 내용",
                 "스쿨데이는 학교가 나이스에 등록한 급식, 시간표, 학사 일정 정보를 보기 쉽게 보여 주고, 학생들이 이야기를 나누는 커뮤니티를 제공하는 앱입니다."),
                ("정보의 정확성",
                 "표시되는 학교 정보는 나이스 교육정보 개방 포털의 공공데이터이며, 학교 사정에 따라 실제와 다를 수 있습니다. 중요한 일정과 알레르기 정보는 학교 안내를 함께 확인해 주세요."),
                ("수업 시간 표시",
                 "교시별 시작·종료 시각은 사용자가 설정한 값으로 계산한 것이며 학교가 제공한 정보가 아닙니다."),
                ("커뮤니티 이용",
                 "커뮤니티는 만 14세 이상만 이용할 수 있습니다. 글과 댓글의 책임은 작성자에게 있으며, 커뮤니티 규칙을 어긴 글은 가려지거나 삭제될 수 있고 작성자의 이용이 제한될 수 있습니다. 다른 사람의 권리를 침해하는 글에 대해 삭제 요청이 들어오면 운영자는 글을 가리거나 삭제할 수 있습니다."),
                ("서비스 변경",
                 "공공데이터 제공 방식이 바뀌거나 운영상 필요한 경우 서비스 내용이 변경되거나 중단될 수 있습니다."),
                ("문의", contact),
            ]
        case .community:
            return [
                ("누가 쓸 수 있나요",
                 "만 14세 이상이면 Apple 로그인으로 시작할 수 있어요. 글에는 닉네임과 학교급(초등·중등·고등)만 보이고, 학교 이름과 실명은 보이지 않아요."),
                ("올리면 안 되는 것",
                 "· 욕설, 비하, 혐오 표현\n· 특정인을 따돌리거나 괴롭히는 글, 뒷담화\n· 이름, 학교·반, 연락처, 주소, SNS 계정, 사진 같은 개인정보 (나와 다른 사람 모두)\n· 선정적이거나 폭력적인 내용\n· 만남을 요구하거나 연락처를 묻는 글\n· 광고, 도배, 링크\n· 시험 문제 유출 등 불법이거나 규칙에 어긋나는 내용"),
                ("불편한 글을 봤다면",
                 "글이나 댓글의 메뉴에서 신고할 수 있어요. 여러 명이 신고한 글은 자동으로 가려지고 운영자가 확인해요. 보고 싶지 않은 사용자는 차단하면 그 사람의 글과 댓글이 보이지 않아요."),
                ("규칙을 어기면",
                 "글이 가려지거나 삭제되고, 반복되면 커뮤니티 이용이 정지될 수 있어요."),
                ("힘든 일이 있다면",
                 "괴롭힘이나 위험한 상황은 혼자 해결하려 하지 말고 보호자나 선생님에게 알려 주세요. 학교폭력 신고·상담은 117, 청소년 상담은 1388로 전화할 수 있어요."),
                ("문의", contact),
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
