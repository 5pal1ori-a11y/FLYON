import SceneKit
import SwiftUI

struct SceneHost3D: UIViewRepresentable {
    let ride: RideController

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = ride.scene
        v.pointOfView = ride.cameraNode
        v.antialiasingMode = .multisampling2X
        v.preferredFramesPerSecond = 60
        v.rendersContinuously = true
        v.isPlaying = true
        v.backgroundColor = UIColor(red: 0.8, green: 0.88, blue: 0.97, alpha: 1)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

/// 3D 직접 타기 화면: 화면을 좌우로 밀어 방향을 바꾸고, 브레이크·점프 버튼을 쓴다
struct RideView: View {
    @ObservedObject var ride: RideController
    let onClose: () -> Void
    let onRetry: () -> Void

    var body: some View {
        ZStack {
            SceneHost3D(ride: ride).ignoresSafeArea()

            // 화면 어디든 좌우로 밀면 방향 전환
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if !ride.tilt { ride.steer = clamp(Double(v.translation.width) / 110, -1, 1) }
                        }
                        .onEnded { _ in
                            if !ride.tilt { ride.steer = 0 }
                        }
                )

            VStack(spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ride.slope.difficulty.symbol) \(ride.slope.name)")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(ride.slope.difficulty.color)
                        Text(String(format: "%.1f초", ride.time))
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(ride.speedKmh) km/h")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .monospacedDigit()
                        Text("❄️ \(ride.coins)/\(ride.coinTotal)  🚩 \(ride.gates)/\(ride.gateTotal)")
                            .font(.system(size: 13, weight: .bold))
                    }
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(.white, in: Circle())
                            .foregroundStyle(Palette.deep)
                    }
                    .padding(.leading, 6)
                }
                .padding(12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))

                if let m = ride.message {
                    Text(m)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer()

                if ride.result == nil {
                    HStack(alignment: .bottom) {
                        HoldButton(title: "브레이크", symbol: "hand.raised.fill", color: .red) { ride.braking = $0 }
                        Spacer()
                        VStack(spacing: 6) {
                            Toggle(isOn: $ride.tilt) {
                                Text("기울여 조종").font(.system(size: 12, weight: .bold))
                            }
                            .toggleStyle(.button)
                            .tint(.blue)
                            Text(ride.tilt ? "폰을 좌우로 기울여요" : "← 화면을 밀어 방향 →")
                                .font(.system(size: 12, weight: .bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.white.opacity(0.8), in: Capsule())
                        }
                        Spacer()
                        Button {
                            ride.jumpQueued = true
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                                Text("점프").font(.system(size: 13, weight: .heavy))
                            }
                            .frame(width: 86, height: 86)
                            .background(Color.blue.opacity(0.85), in: Circle())
                            .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if let c = ride.countdown {
                Text("\(c)")
                    .font(.system(size: 120, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 10)
                    .id(c)
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            }

            if let r = ride.result {
                Color.black.opacity(0.35).ignoresSafeArea()
                RideResultCard(result: r, slope: ride.slope, onRetry: onRetry, onClose: onClose)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: ride.message)
        .animation(.spring(duration: 0.3), value: ride.countdown)
        .animation(.spring(duration: 0.35), value: ride.result != nil)
        .statusBarHidden()
    }
}

struct HoldButton: View {
    let title: String
    let symbol: String
    let color: Color
    let onChange: (Bool) -> Void
    @State private var down = false

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 26))
            Text(title).font(.system(size: 13, weight: .heavy))
        }
        .frame(width: 86, height: 86)
        .background(color.opacity(down ? 1 : 0.8), in: Circle())
        .foregroundStyle(.white)
        .scaleEffect(down ? 0.92 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !down { down = true; onChange(true) }
                }
                .onEnded { _ in
                    down = false
                    onChange(false)
                }
        )
    }
}

struct RideResultCard: View {
    let result: RideController.Result
    let slope: Slope
    let onRetry: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("🏁 도착!").font(.system(size: 30, weight: .black, design: .rounded))
            Text(String(repeating: "⭐️", count: result.stars) + String(repeating: "☆", count: 3 - result.stars))
                .font(.system(size: 34))
            Text("\(slope.difficulty.symbol) \(slope.name) · \(String(format: "%.1f초", result.time))")
                .font(.system(size: 16, weight: .bold))
            if result.newBest {
                Text(result.best == nil ? "첫 기록!" : "🎉 신기록! (이전 \(String(format: "%.1f초", result.best ?? 0)))")
                    .font(.system(size: 14, weight: .heavy)).foregroundStyle(.orange)
            } else if let b = result.best {
                Text("최고 기록 \(String(format: "%.1f초", b))").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                StatTile(title: "눈꽃", value: "\(result.coins)/\(result.coinTotal)")
                StatTile(title: "깃발 문", value: "\(result.gates)/\(result.gateTotal)")
                StatTile(title: "트릭", value: "\(result.tricks)")
                StatTile(title: "넘어짐", value: "\(result.crashes)")
            }
            Text("점수 \(result.score)").font(.system(size: 22, weight: .heavy, design: .rounded))
            if result.reward > 0 {
                Text("🎁 시범 주행 보상 +\(won(result.reward)) · 오늘 보상 \(result.rewardLeft)번 남음")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
            } else {
                Text("오늘 보상은 다 받았어요 (하루 3번). 기록 도전은 계속 가능!")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button(action: onRetry) {
                    Text("다시 타기").font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color(white: 0.92), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(Palette.deep)
                }
                Button(action: onClose) {
                    Text("스키장으로").font(.system(size: 16, weight: .heavy)).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color(red: 0.16, green: 0.42, blue: 0.92), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(20)
        .background(.white, in: RoundedRectangle(cornerRadius: 26))
        .padding(.horizontal, 20)
        .shadow(radius: 20)
    }
}
