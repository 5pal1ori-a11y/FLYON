import SwiftUI
import UIKit

/// 음성 입력. 인식된 글자는 글로 입력한 것과 똑같이 에이전트로 보낸다.
struct VoiceInputView: View {
    enum Phase {
        case preparing, listening, finishing, denied, unavailable
    }

    let onFinish: (String) -> Void
    @StateObject private var recognizer = SpeechRecognizer()
    @State private var phase: Phase = .preparing

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.muted)
                .padding(.top, 26)

            ScrollView {
                Text(bodyText)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(recognizer.transcript.isEmpty ? Theme.faint : Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
            }

            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<24, id: \.self) { index in
                    Capsule()
                        .fill(Theme.ink.opacity(phase == .listening ? 0.9 : 0.15))
                        .frame(width: 3, height: barHeight(index))
                }
            }
            .frame(height: 44)
            .animation(.easeOut(duration: 0.12), value: recognizer.level)
            .padding(.bottom, 22)
            .accessibilityHidden(true)

            HStack(spacing: 10) {
                Button("취소") {
                    recognizer.cancel()
                    onFinish("")
                }
                .buttonStyle(SecondaryButtonStyle())

                if phase == .denied {
                    Button("설정 열기") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button(phase == .finishing ? "정리하는 중" : "보내기") {
                        phase = .finishing
                        Task {
                            let text = await recognizer.stop()
                            onFinish(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(phase != .listening || recognizer.transcript.isEmpty)
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.bottom, 16)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(phase == .finishing)
        .task { await begin() }
        .onDisappear { recognizer.cancel() }
    }

    private var title: String {
        switch phase {
        case .preparing: return "준비하는 중"
        case .listening: return "듣고 있습니다"
        case .finishing: return "정리하는 중"
        case .denied: return "권한이 필요합니다"
        case .unavailable: return "음성 입력을 쓸 수 없습니다"
        }
    }

    private var bodyText: String {
        switch phase {
        case .denied: return "마이크와 음성 인식 권한을 허용해야 음성으로 입력할 수 있습니다."
        case .unavailable: return "지금은 음성 인식을 사용할 수 없습니다. 잠시 뒤 다시 시도하거나 글로 입력해 주세요."
        default: return recognizer.transcript.isEmpty ? "요청을 말씀해 주세요" : recognizer.transcript
        }
    }

    private func barHeight(_ index: Int) -> CGFloat {
        guard phase == .listening else { return 4 }
        let center = 11.5
        let falloff = 1 - min(1, abs(Double(index) - center) / 14)
        let wave = 0.55 + 0.45 * sin(Double(index) * 1.7)
        return CGFloat(4 + 40 * recognizer.level * falloff * wave)
    }

    private func begin() async {
        if DebugShot.isActive { phase = .listening; return }
        guard await recognizer.requestPermission() else { phase = .denied; return }
        do {
            try recognizer.start()
            phase = .listening
        } catch {
            phase = .unavailable
        }
    }
}
