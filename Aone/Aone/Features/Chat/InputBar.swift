import SwiftUI

/// 입력창: 첨부 · 글 · 음성 입력 · 보내기/중단
struct InputBar: View {
    @Binding var text: String
    @Binding var attachments: [Attachment]
    var focused: FocusState<Bool>.Binding
    let isRunning: Bool     // 이 대화에서 작업이 실행 중
    let isBusy: Bool        // 보낼 수 없는 상태
    let importing: Bool
    let onSend: () -> Void
    let onStop: () -> Void
    let onPickFile: () -> Void
    let onPickPhoto: () -> Void
    let onNotice: (String) -> Void

    @StateObject private var recognizer = SpeechRecognizer()

    private var canSend: Bool {
        !isBusy && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty || importing {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments) { attachment in
                            AttachmentChip(title: attachment.title, kind: attachment.kind) {
                                attachments.removeAll { $0.id == attachment.id }
                            }
                        }
                        if importing {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("파일 읽는 중").font(.aoneCaption).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button(action: onPickFile) { Label("파일 첨부", systemImage: "doc") }
                    Button(action: onPickPhoto) { Label("사진 첨부", systemImage: "photo") }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 40, height: 40)
                }
                .disabled(isBusy || recognizer.isRecording)
                .accessibilityLabel("첨부")

                Group {
                    if recognizer.isRecording {
                        HStack(spacing: 8) {
                            Circle().fill(Theme.negative).frame(width: 8, height: 8).opacity(0.4 + recognizer.level * 0.6)
                            Text(recognizer.transcript.isEmpty ? "듣고 있어요" : recognizer.transcript)
                                .font(.aoneBody)
                                .foregroundStyle(recognizer.transcript.isEmpty ? Theme.secondary : Theme.ink)
                                .lineLimit(3)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 10)
                    } else {
                        TextField("AONE에게 요청하기", text: $text, axis: .vertical)
                            .font(.aoneBody)
                            .lineLimit(1...5)
                            .focused(focused)
                            .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))

                if isRunning {
                    circleButton(symbol: "stop.fill", filled: true, label: "중단", action: onStop)
                } else if recognizer.isRecording {
                    circleButton(symbol: "checkmark", filled: true, label: "음성 입력 완료", action: finishRecording)
                } else if canSend {
                    circleButton(symbol: "arrow.up", filled: true, label: "보내기", action: onSend)
                } else {
                    circleButton(symbol: "mic", filled: false, label: "음성 입력", action: startRecording)
                        .disabled(isBusy)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Theme.background)
        .overlay(alignment: .top) { Divider().overlay(Theme.divider) }
        .onDisappear { recognizer.cancel() }
    }

    private func circleButton(symbol: String, filled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(filled ? Theme.onInk : Theme.ink)
                .frame(width: 40, height: 40)
                .background(filled ? Theme.ink : Theme.surface, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func startRecording() {
        focused.wrappedValue = false
        Task {
            guard await recognizer.requestPermission() else {
                onNotice("음성 입력을 쓰려면 iPhone 설정에서 AONE의 마이크와 음성 인식을 허용해 주세요.")
                return
            }
            do {
                try recognizer.start()
            } catch {
                onNotice("지금은 음성 인식을 쓸 수 없어요. 잠시 후 다시 시도해 주세요.")
            }
        }
    }

    private func finishRecording() {
        Task {
            let spoken = await recognizer.stop()
            guard !spoken.isEmpty else { return }
            text = text.isEmpty ? spoken : text + " " + spoken
        }
    }
}
