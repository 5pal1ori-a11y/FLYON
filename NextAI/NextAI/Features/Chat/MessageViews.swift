import SwiftUI
import UIKit

struct UserMessageView: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(message.attachmentNames, id: \.self) { name in
                HStack(spacing: 6) {
                    Image(systemName: "paperclip").font(.caption)
                    Text(name).font(.caption).lineLimit(1)
                }
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.line, lineWidth: 1))
            }
            Text(message.text)
                .font(.body)
                .lineSpacing(3)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 44)
    }
}

struct AssistantMessageView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var speaker: Speaker
    let message: ChatMessage
    let isLast: Bool
    @State private var copied = false

    private var task: TaskRun { message.task ?? TaskRun(status: .completed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if task.hasDetail {
                TaskCard(task: task)
            } else if task.status == .running {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(task.title.isEmpty ? "요청을 분석하는 중" : "답변을 작성하는 중")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 4)
            }

            if !message.text.isEmpty {
                MarkdownView(message.text)
            }

            if let verification = task.verification, !verification.notes.isEmpty {
                NoteBox(
                    icon: verification.status == "corrected" ? "checkmark.shield" : "exclamationmark.triangle",
                    title: verification.status == "corrected" ? "검증에서 찾아 고친 부분" : "확인이 필요한 부분",
                    lines: verification.notes,
                    tint: verification.status == "corrected" ? Theme.muted : Theme.warning
                )
            }

            if !task.sources.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "출처")
                    ForEach(task.sources) { source in
                        if let url = URL(string: source.url) {
                            Link(destination: url) {
                                HStack(spacing: 8) {
                                    Image(systemName: "link").font(.caption)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(source.title).font(.footnote.weight(.medium)).lineLimit(1)
                                        Text(url.host ?? source.url).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(Theme.faint)
                                }
                                .foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }
            }

            if task.status == .failed || task.status == .cancelled {
                NoteBox(
                    icon: task.status == .failed ? "xmark.octagon" : "stop.circle",
                    title: task.status == .failed ? "작업을 완료하지 못했습니다" : "작업이 중단되었습니다",
                    lines: [task.errorMessage ?? "알 수 없는 이유로 끝나지 않았습니다."],
                    tint: task.status == .failed ? Theme.danger : Theme.muted
                )
            }

            if task.status != .running && task.status != .awaitingApproval {
                actions
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        HStack(spacing: 4) {
            if !message.text.isEmpty {
                actionButton(copied ? "checkmark" : "doc.on.doc", copied ? "복사됨" : "복사") {
                    UIPasteboard.general.string = message.text
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                }
                ShareLink(item: message.text) {
                    actionLabel("square.and.arrow.up", "공유")
                }
                .buttonStyle(.plain)
                if speaker.speakingID == message.id {
                    actionButton("stop.circle", "읽기 중지") { speaker.stop() }
                } else {
                    actionButton("speaker.wave.2", "읽어 주기") { speaker.speak(message.text, id: message.id) }
                }
            }
            if isLast && !model.isRunning {
                actionButton("arrow.clockwise", "다시 실행") { model.retry(message.id) }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, -8)
    }

    private func actionLabel(_ icon: String, _ label: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.muted)
            .frame(width: 36, height: 32)
            .contentShape(Rectangle())
            .accessibilityLabel(label)
    }

    private func actionButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { actionLabel(icon, label) }
            .buttonStyle(.plain)
    }
}

struct NoteBox: View {
    let icon: String
    let title: String
    let lines: [String]
    let tint: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.footnote.weight(.semibold))
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.footnote).foregroundStyle(Theme.muted).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}

// MARK: - 작업 진행 카드

/// 작업 이름, 계획, 실행 단계, 사용한 도구, 오류, 검증 결과를 보여 준다.
/// 모델의 내부 추론은 보여 주지 않는다. 여기 있는 것은 실제로 실행된 단계의 기록이다.
struct TaskCard: View {
    let task: TaskRun
    @State private var expandedOverride: Bool?

    private var expanded: Bool {
        expandedOverride ?? (task.status != .completed)
    }

    private var failedCount: Int {
        task.steps.filter { $0.status == .failed }.count
    }

    private var statusLine: String {
        switch task.status {
        case .running:
            if let step = task.steps.last(where: { $0.status == .running }) { return step.title }
            return task.steps.isEmpty ? "계획을 세웠습니다. 실행을 시작합니다" : "답변을 정리하는 중"
        case .awaitingApproval:
            return "승인을 기다리는 중"
        case .completed:
            var parts = ["완료"]
            if !task.steps.isEmpty { parts.append("\(task.steps.count)단계") }
            if let finished = task.finishedAt {
                let seconds = max(1, Int(finished.timeIntervalSince(task.startedAt).rounded()))
                parts.append(seconds >= 60 ? "\(seconds / 60)분 \(seconds % 60)초" : "\(seconds)초")
            }
            if failedCount > 0 { parts.append("실패 \(failedCount)건") }
            return parts.joined(separator: " · ")
        case .failed:
            return "완료하지 못함"
        case .cancelled:
            return "중단됨"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expandedOverride = !expanded }
            } label: {
                HStack(spacing: 12) {
                    statusIcon
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title.isEmpty ? "작업" : task.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(statusLine)
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded && (!task.plan.isEmpty || !task.steps.isEmpty) {
                Rectangle().fill(Theme.line).frame(height: 0.5)
                VStack(alignment: .leading, spacing: 16) {
                    if !task.plan.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel(text: "계획")
                            ForEach(Array(task.plan.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.caption.monospacedDigit().weight(.medium))
                                        .foregroundStyle(Theme.faint)
                                        .frame(width: 14, alignment: .leading)
                                    Text(step)
                                        .font(.footnote)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if !task.steps.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(text: "실행")
                            ForEach(task.steps) { step in
                                StepRow(step: step)
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch task.status {
        case .running:
            ProgressView().controlSize(.small)
        case .awaitingApproval:
            Image(systemName: "hand.raised.fill").font(.subheadline).foregroundStyle(Theme.warning)
        case .completed:
            Image(systemName: failedCount > 0 ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.body).foregroundStyle(failedCount > 0 ? Theme.warning : Theme.ink)
        case .failed:
            Image(systemName: "xmark.circle.fill").font(.body).foregroundStyle(Theme.danger)
        case .cancelled:
            Image(systemName: "stop.circle.fill").font(.body).foregroundStyle(Theme.muted)
        }
    }
}

private struct StepRow: View {
    let step: TaskStep

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: 14, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                    .font(.footnote)
                    .foregroundStyle(step.status == .rejected ? Theme.muted : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !step.detail.isEmpty {
                    Text(step.detail)
                        .font(.caption)
                        .foregroundStyle(step.status == .failed ? Theme.danger : Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch step.status {
        case .running:
            ProgressView().controlSize(.mini)
        case .waiting:
            Image(systemName: "hand.raised").font(.caption).foregroundStyle(Theme.warning)
        case .done:
            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.ink)
        case .failed:
            Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Theme.danger)
        case .rejected:
            Image(systemName: "minus").font(.caption.weight(.bold)).foregroundStyle(Theme.muted)
        }
    }
}
