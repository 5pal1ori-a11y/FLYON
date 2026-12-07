import SpriteKit
import SwiftUI

@main
struct SnowRebuildApp: App {
    @StateObject private var store = GameStore()

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @ObservedObject var store: GameStore

    var body: some View {
        switch store.screen {
        case .menu:
            MenuView(store: store)
        case .game:
            GameView(store: store)
        }
    }
}

/// SpriteKit 화면. 제스처를 직접 붙이기 위해 SKView를 그대로 쓴다.
struct SceneHost: UIViewRepresentable {
    let scene: GameScene

    func makeUIView(context: Context) -> SKView {
        let v = SKView()
        v.ignoresSiblingOrder = true
        v.isMultipleTouchEnabled = true
        v.preferredFramesPerSecond = 60
        v.presentScene(scene)
        return v
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        if uiView.scene !== scene { uiView.presentScene(scene) }
    }
}

// MARK: - 시작 화면

struct MenuView: View {
    @ObservedObject var store: GameStore
    @State private var confirmNew = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Palette.sky, Color(red: 0.75, green: 0.86, blue: 0.98), .white], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            MountainBackdrop()
                .ignoresSafeArea()
            SnowfallView()
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 14) {
                Spacer().frame(height: 40)
                Text("⛷️")
                    .font(.system(size: 64))
                Text("스노우 리빌드")
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(Palette.deep)
                    .shadow(color: .white.opacity(0.8), radius: 6)
                Text("망해 가는 스키장을 인수했다.\n코스와 리프트를 다시 설계해 전설의 설산으로!")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.deep.opacity(0.75))
                Spacer()

                VStack(spacing: 12) {
                    if store.hasSave {
                        Button {
                            store.continueGame()
                        } label: {
                            MenuButtonLabel(title: "이어하기", subtitle: store.saveSummary, symbol: "play.fill", tint: Color(red: 0.13, green: 0.55, blue: 0.95))
                        }
                    }
                    Button {
                        if store.hasSave { confirmNew = true } else { store.newGame() }
                    } label: {
                        MenuButtonLabel(title: "새 스키장 인수", subtitle: "매번 다른 산이 나와요", symbol: "mountain.2.fill", tint: Color(red: 0.95, green: 0.45, blue: 0.2))
                    }
                    Button {
                        store.showHelp = true
                    } label: {
                        MenuButtonLabel(title: "게임 방법", subtitle: "코스 그리기 · 리프트 · 손님 관리", symbol: "questionmark.circle.fill", tint: Color(red: 0.4, green: 0.4, blue: 0.55))
                    }
                }
                .padding(.horizontal, 24)
                Spacer().frame(height: 30)
            }
        }
        .alert("새로 시작할까요?", isPresented: $confirmNew) {
            Button("새로 시작", role: .destructive) { store.newGame() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("지금 저장된 스키장은 사라져요.")
        }
        .sheet(isPresented: $store.showHelp) { HelpView() }
    }
}

struct MenuButtonLabel: View {
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(tint, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Palette.deep)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(12)
        .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: Palette.deep.opacity(0.12), radius: 10, y: 4)
    }
}

/// 시작 화면 뒤 설산 그림
struct MountainBackdrop: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func mountain(_ peaks: [(CGFloat, CGFloat)], base: CGFloat, color: Color, snowCap: Bool) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: h))
                p.addLine(to: CGPoint(x: 0, y: h * base))
                for (x, y) in peaks { p.addLine(to: CGPoint(x: w * x, y: h * y)) }
                p.addLine(to: CGPoint(x: w, y: h * base))
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
                if snowCap {
                    for (x, y) in peaks where y < base - 0.05 {
                        var cap = Path()
                        cap.move(to: CGPoint(x: w * x, y: h * y))
                        cap.addLine(to: CGPoint(x: w * (x + 0.07), y: h * (y + 0.06)))
                        cap.addLine(to: CGPoint(x: w * (x + 0.02), y: h * (y + 0.05)))
                        cap.addLine(to: CGPoint(x: w * (x - 0.03), y: h * (y + 0.065)))
                        cap.addLine(to: CGPoint(x: w * (x - 0.07), y: h * (y + 0.06)))
                        cap.closeSubpath()
                        ctx.fill(cap, with: .color(.white))
                    }
                }
            }
            mountain([(0.2, 0.42), (0.38, 0.52), (0.62, 0.36), (0.85, 0.5)], base: 0.6, color: Color(red: 0.55, green: 0.66, blue: 0.85), snowCap: true)
            mountain([(0.1, 0.62), (0.35, 0.55), (0.55, 0.66), (0.8, 0.58)], base: 0.72, color: Color(red: 0.82, green: 0.88, blue: 0.97), snowCap: false)
            mountain([(0.3, 0.8), (0.7, 0.76)], base: 0.84, color: .white, snowCap: false)
            // 리프트 줄
            var cable = Path()
            cable.move(to: CGPoint(x: w * 0.18, y: h * 0.9))
            cable.addLine(to: CGPoint(x: w * 0.6, y: h * 0.39))
            ctx.stroke(cable, with: .color(Palette.deep.opacity(0.5)), lineWidth: 1.5)
            for i in 1..<6 {
                let t = CGFloat(i) / 6
                let x = w * (0.18 + 0.42 * t), y = h * (0.9 - 0.51 * t)
                ctx.fill(Path(roundedRect: CGRect(x: x - 7, y: y + 1, width: 14, height: 11), cornerRadius: 3),
                         with: .color(Color(red: 0.88, green: 0.2, blue: 0.25)))
            }
        }
    }
}

/// 천천히 내리는 눈
struct SnowfallView: View {
    private let flakes: [(x: CGFloat, speed: CGFloat, size: CGFloat, drift: CGFloat)] = (0..<70).map { _ in
        (CGFloat.random(in: 0...1), CGFloat.random(in: 0.03...0.09), CGFloat.random(in: 2...5), CGFloat.random(in: 0...6.28))
    }

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                for f in flakes {
                    let y = (CGFloat(t) * f.speed + f.drift).truncatingRemainder(dividingBy: 1.1) - 0.05
                    let x = f.x * size.width + sin(CGFloat(t) * 0.8 + f.drift) * 12
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y * size.height, width: f.size, height: f.size)), with: .color(.white.opacity(0.9)))
                }
            }
        }
    }
}
