import SwiftUI

/// "Apple 지도 · 오전 10:42 조회" 형식의 출처 표기
struct SourceStamp: View {
    let source: String
    let date: Date
    var verb = "조회"

    var body: some View {
        Text("\(source) · \(Format.clock(date)) \(verb)")
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityLabel("출처 \(source), \(Format.clock(date)) \(verb)")
    }
}

/// 색에만 의존하지 않도록 아이콘과 글자를 함께 쓰는 상태 표시
struct StatusBadge: View {
    enum Kind { case good, caution, warning, neutral }

    let text: String
    let kind: Kind

    private var color: Color {
        switch kind {
        case .good: return Theme.onTime
        case .caution: return Theme.delay
        case .warning: return Theme.alert
        case .neutral: return Theme.textSecondary
        }
    }

    private var icon: String {
        switch kind {
        case .good: return "checkmark.circle.fill"
        case .caution: return "clock.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .neutral: return "info.circle.fill"
        }
    }

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, Theme.Space.xs)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.Radius.badge))
    }
}

/// 빈 화면·오류 화면 공통
struct MessageState: View {
    let icon: String
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            Image(systemName: icon)
                .font(.title)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Space.xl)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.brand.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

/// 원형 아이콘 버튼. 터치 영역 44pt 이상.
struct CircleIconButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct PlaceRow: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: icon)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
