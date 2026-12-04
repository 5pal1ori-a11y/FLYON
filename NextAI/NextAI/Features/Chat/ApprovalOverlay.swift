import SwiftUI

/// 데이터를 바꾸는 작업을 실행하기 전에 보여 주는 승인 화면.
/// 실행할 작업, 대상, 변경될 데이터, 예상 결과, 취소 가능 여부를 실제 실행 인자로 표시한다.
struct ApprovalOverlay: View {
    @EnvironmentObject private var model: AppModel
    let request: ApprovalRequest

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "hand.raised.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.warning)
                    Text("승인이 필요합니다")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                }
                Text(request.action)
                    .font(.title3.weight(.bold))
                    .padding(.top, 10)

                VStack(alignment: .leading, spacing: 14) {
                    field("대상", request.target)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("변경될 내용").font(.caption).foregroundStyle(Theme.muted)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(request.changes.enumerated()), id: \.offset) { index, item in
                                if index > 0 { Rectangle().fill(Theme.line).frame(height: 0.5) }
                                HStack(alignment: .top, spacing: 12) {
                                    Text(item.label)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.muted)
                                        .frame(width: 72, alignment: .leading)
                                    Text(item.value)
                                        .font(.footnote.weight(.medium))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 12)
                            }
                        }
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                    }
                    field("예상 결과", request.outcome)
                    field("취소 가능 여부", request.reversibility)
                }
                .padding(.top, 18)

                HStack(spacing: 10) {
                    Button("거부") { model.resolveApproval(false) }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("승인하고 실행") { model.resolveApproval(true) }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(.top, 22)
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
            .accessibilityAddTraits(.isModal)
        }
    }

    private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.footnote).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
