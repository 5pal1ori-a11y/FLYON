import SwiftUI

// MARK: - 마이크 버튼 (레슨·회화 공용)

struct MicButton: View {
    let isRecording: Bool
    let level: Double
    var busy: Bool = false
    var size: CGFloat = 84
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                // 녹음 중에는 소리 크기에 따라 원이 커진다.
                Circle()
                    .fill(SayColor.primary.opacity(0.15))
                    .frame(width: size, height: size)
                    .scaleEffect(isRecording ? 1.25 + CGFloat(level) * 0.6 : 1)
                    .animation(.easeOut(duration: 0.12), value: level)
                Circle()
                    .fill(isRecording ? SayColor.danger : SayColor.primary)
                    .frame(width: size, height: size)
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: size * 0.36, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: size * 1.9, height: size * 1.5)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(isRecording ? "녹음 끝내기" : "말하기 시작")
    }
}
