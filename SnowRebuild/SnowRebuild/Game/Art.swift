import SpriteKit
import SwiftUI
import UIKit

// 모든 그림은 코드로 직접 그린 오리지널이다. (외부 이미지·폰트 없음)

enum Palette {
    static let jackets: [UIColor] = [
        UIColor(red: 0.93, green: 0.26, blue: 0.30, alpha: 1),
        UIColor(red: 0.20, green: 0.48, blue: 0.95, alpha: 1),
        UIColor(red: 1.00, green: 0.62, blue: 0.10, alpha: 1),
        UIColor(red: 0.55, green: 0.30, blue: 0.85, alpha: 1),
        UIColor(red: 0.10, green: 0.70, blue: 0.62, alpha: 1),
        UIColor(red: 0.98, green: 0.40, blue: 0.70, alpha: 1),
        UIColor(red: 0.25, green: 0.25, blue: 0.30, alpha: 1),
        UIColor(red: 0.95, green: 0.85, blue: 0.20, alpha: 1),
    ]
    static var jacketCount: Int { jackets.count }
    static let vip = UIColor(red: 1.0, green: 0.78, blue: 0.10, alpha: 1)

    static let ink = UIColor(red: 0.10, green: 0.14, blue: 0.22, alpha: 1)
    static let sky = Color(red: 0.36, green: 0.62, blue: 0.95)
    static let deep = Color(red: 0.08, green: 0.16, blue: 0.32)
    static let ice = Color(red: 0.90, green: 0.95, blue: 1.0)
}

extension Difficulty {
    var uiColor: UIColor {
        switch self {
        case .green: return UIColor(red: 0.13, green: 0.66, blue: 0.32, alpha: 1)
        case .blue: return UIColor(red: 0.16, green: 0.42, blue: 0.92, alpha: 1)
        case .red: return UIColor(red: 0.88, green: 0.20, blue: 0.22, alpha: 1)
        case .black: return UIColor(red: 0.10, green: 0.10, blue: 0.13, alpha: 1)
        }
    }

    var color: Color { Color(uiColor: uiColor) }
}

extension LiftKind {
    var uiColor: UIColor {
        switch self {
        case .carpet: return UIColor(red: 0.45, green: 0.50, blue: 0.58, alpha: 1)
        case .chair2: return UIColor(red: 0.20, green: 0.45, blue: 0.85, alpha: 1)
        case .chair4: return UIColor(red: 0.95, green: 0.50, blue: 0.10, alpha: 1)
        case .gondola: return UIColor(red: 0.85, green: 0.15, blue: 0.25, alpha: 1)
        }
    }
}

enum Art {
    static let tile: CGFloat = 32

    static func image(_ size: CGSize, _ draw: (CGContext) -> Void) -> SKTexture {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 3
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in draw(ctx.cgContext) }
        return SKTexture(image: img)
    }

    // MARK: 지형

    /// 눈 덮인 산 지형을 음영(햇빛·등고선)까지 넣어 한 장으로 그린다
    static func terrainTexture(_ t: Terrain) -> SKTexture {
        let px = 10
        let cols = Terrain.cols, rows = Terrain.rows
        let w = cols * px, h = rows * px
        var data = [UInt8](repeating: 255, count: w * h * 4)

        func height(_ gx: Double, _ gy: Double) -> Double {
            let x = clamp(gx, 0, Double(cols - 1)), y = clamp(gy, 0, Double(rows - 1))
            let x0 = Int(x), y0 = Int(y)
            let x1 = min(cols - 1, x0 + 1), y1 = min(rows - 1, y0 + 1)
            let tx = x - Double(x0), ty = y - Double(y0)
            let a = t.height[y0 * cols + x0], b = t.height[y0 * cols + x1]
            let c = t.height[y1 * cols + x0], d = t.height[y1 * cols + x1]
            return lerp(lerp(a, b, tx), lerp(c, d, tx), ty)
        }

        var noise = SplitMix(seed: 7)
        for y in 0..<h {
            for x in 0..<w {
                let gx = (Double(x) + 0.5) / Double(px) - 0.5
                let gy = (Double(y) + 0.5) / Double(px) - 0.5
                let hh = height(gx, gy)
                let dx = (height(gx + 0.25, gy) - height(gx - 0.25, gy)) * 2
                let dy = (height(gx, gy + 0.25) - height(gx, gy - 0.25)) * 2
                // 법선과 왼쪽 위 햇빛
                let nx = -dx * 0.35, ny = -dy * 0.35, nz = 1.0
                let nl = (nx * nx + ny * ny + nz * nz).squareRoot()
                let shade = clamp(((nx * -0.55) + (ny * -0.45) + nz * 0.7) / nl + 0.05, 0, 1)
                let tile = GridPos(min(cols - 1, x / px), min(rows - 1, y / px))
                let kind = t.kindAt(tile)
                let grain = (noise.unit() - 0.5) * 0.03
                var r = 0.80 + 0.20 * shade + grain
                var g = 0.86 + 0.14 * shade + grain
                var b = 0.95 + 0.05 * shade + grain
                switch kind {
                case .rock:
                    let v = 0.42 + 0.22 * shade + grain * 4
                    r = v; g = v + 0.01; b = v + 0.04
                case .forest:
                    r -= 0.07; g -= 0.04; b -= 0.02
                case .base:
                    let stripe = (x % (px * 2) == 0 && y > (Terrain.rows - 2) * px)
                    r = stripe ? 0.92 : 0.78 + grain
                    g = stripe ? 0.92 : 0.81 + grain
                    b = stripe ? 0.94 : 0.86 + grain
                case .snow:
                    break
                }
                // 등고선
                if kind != .base {
                    let f = hh / 8 - floor(hh / 8)
                    if f < 0.035 { r -= 0.06; g -= 0.04; b -= 0.01 }
                }
                let i = (y * w + x) * 4
                data[i] = UInt8(clamp(r, 0, 1) * 255)
                data[i + 1] = UInt8(clamp(g, 0, 1) * 255)
                data[i + 2] = UInt8(clamp(b, 0, 1) * 255)
                data[i + 3] = 255
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(data) as CFData)!
        let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs,
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        let tex = SKTexture(cgImage: img)
        tex.filteringMode = .linear
        return tex
    }

    // MARK: 나무·바위

    static let tree: SKTexture = Art.image(CGSize(width: 24, height: 30)) { c in
        c.setFillColor(UIColor(red: 0.36, green: 0.24, blue: 0.16, alpha: 1).cgColor)
        c.fill(CGRect(x: 10.5, y: 23, width: 3, height: 6))
        let greens = [UIColor(red: 0.10, green: 0.38, blue: 0.24, alpha: 1), UIColor(red: 0.13, green: 0.46, blue: 0.28, alpha: 1),
                      UIColor(red: 0.16, green: 0.53, blue: 0.32, alpha: 1)]
        for (i, col) in greens.enumerated() {
            let top = CGFloat(i) * 6, bottom = CGFloat(i) * 6 + 14, half = CGFloat(11 - i * 2)
            c.setFillColor(col.cgColor)
            c.beginPath()
            c.move(to: CGPoint(x: 12, y: top))
            c.addLine(to: CGPoint(x: 12 + half, y: bottom))
            c.addLine(to: CGPoint(x: 12 - half, y: bottom))
            c.closePath()
            c.fillPath()
            c.setFillColor(UIColor.white.withAlphaComponent(0.85).cgColor)
            c.beginPath()
            c.move(to: CGPoint(x: 12, y: top))
            c.addLine(to: CGPoint(x: 12 + half * 0.45, y: top + 6))
            c.addLine(to: CGPoint(x: 12 - half * 0.45, y: top + 6))
            c.closePath()
            c.fillPath()
        }
    }

    static let rock: SKTexture = Art.image(CGSize(width: 24, height: 18)) { c in
        c.setFillColor(UIColor(red: 0.38, green: 0.40, blue: 0.45, alpha: 1).cgColor)
        c.fillEllipse(in: CGRect(x: 1, y: 3, width: 22, height: 14))
        c.setFillColor(UIColor(red: 0.52, green: 0.54, blue: 0.60, alpha: 1).cgColor)
        c.fillEllipse(in: CGRect(x: 4, y: 3, width: 12, height: 8))
        c.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
        c.fillEllipse(in: CGRect(x: 6, y: 2, width: 9, height: 4))
    }

    // MARK: 손님

    private static var bodyCache: [Int: SKTexture] = [:]

    /// 위에서 내려다본 스키어(몸통 + 털모자)
    static func body(_ jacket: Int, vip: Bool) -> SKTexture {
        let key = vip ? -1 : jacket
        if let t = bodyCache[key] { return t }
        let col = vip ? Palette.vip : Palette.jackets[jacket % Palette.jackets.count]
        let t = image(CGSize(width: 16, height: 16)) { c in
            c.setFillColor(UIColor.black.withAlphaComponent(0.18).cgColor)
            c.fillEllipse(in: CGRect(x: 2, y: 4, width: 13, height: 11))
            c.setFillColor(col.cgColor)
            c.fillEllipse(in: CGRect(x: 1.5, y: 1.5, width: 13, height: 13))
            c.setStrokeColor(Palette.ink.withAlphaComponent(0.7).cgColor)
            c.setLineWidth(1)
            c.strokeEllipse(in: CGRect(x: 1.5, y: 1.5, width: 13, height: 13))
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: CGRect(x: 5, y: 5, width: 6, height: 6))
            c.setFillColor(col.cgColor)
            c.fillEllipse(in: CGRect(x: 6.5, y: 6.5, width: 3, height: 3))
        }
        bodyCache[key] = t
        return t
    }

    static let skis: SKTexture = Art.image(CGSize(width: 12, height: 22)) { c in
        c.setFillColor(Palette.ink.cgColor)
        let l = UIBezierPath(roundedRect: CGRect(x: 2, y: 0, width: 2.6, height: 22), cornerRadius: 1.3)
        let r = UIBezierPath(roundedRect: CGRect(x: 7.4, y: 0, width: 2.6, height: 22), cornerRadius: 1.3)
        c.addPath(l.cgPath)
        c.addPath(r.cgPath)
        c.fillPath()
    }

    static let dot: SKTexture = Art.image(CGSize(width: 8, height: 8)) { c in
        c.setFillColor(UIColor.white.cgColor)
        c.fillEllipse(in: CGRect(x: 0, y: 0, width: 8, height: 8))
    }

    static let spark: SKTexture = Art.image(CGSize(width: 6, height: 6)) { c in
        c.setFillColor(UIColor.white.cgColor)
        c.fillEllipse(in: CGRect(x: 0, y: 0, width: 6, height: 6))
    }

    // MARK: 예티

    static let yeti: SKTexture = Art.image(CGSize(width: 40, height: 44)) { c in
        let fur = UIColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1)
        let shadow = UIColor(red: 0.72, green: 0.80, blue: 0.92, alpha: 1)
        c.setFillColor(UIColor.black.withAlphaComponent(0.15).cgColor)
        c.fillEllipse(in: CGRect(x: 6, y: 34, width: 28, height: 9))
        // 팔
        c.setFillColor(shadow.cgColor)
        c.fillEllipse(in: CGRect(x: 0, y: 16, width: 11, height: 18))
        c.fillEllipse(in: CGRect(x: 29, y: 16, width: 11, height: 18))
        // 몸
        c.setFillColor(fur.cgColor)
        c.fillEllipse(in: CGRect(x: 5, y: 6, width: 30, height: 34))
        // 털 뾰족
        c.beginPath()
        for i in 0..<5 {
            let x = 9 + CGFloat(i) * 5.5
            c.move(to: CGPoint(x: x, y: 10))
            c.addLine(to: CGPoint(x: x + 2.75, y: 2))
            c.addLine(to: CGPoint(x: x + 5.5, y: 10))
        }
        c.fillPath()
        // 얼굴
        c.setFillColor(UIColor(red: 0.55, green: 0.68, blue: 0.86, alpha: 1).cgColor)
        c.fillEllipse(in: CGRect(x: 11, y: 12, width: 18, height: 15))
        c.setFillColor(UIColor.white.cgColor)
        c.fillEllipse(in: CGRect(x: 13.5, y: 15, width: 6, height: 6))
        c.fillEllipse(in: CGRect(x: 20.5, y: 15, width: 6, height: 6))
        c.setFillColor(Palette.ink.cgColor)
        c.fillEllipse(in: CGRect(x: 15.5, y: 17, width: 3, height: 3))
        c.fillEllipse(in: CGRect(x: 22.5, y: 17, width: 3, height: 3))
        c.setStrokeColor(Palette.ink.cgColor)
        c.setLineWidth(1.4)
        c.beginPath()
        c.move(to: CGPoint(x: 16, y: 23))
        c.addQuadCurve(to: CGPoint(x: 24, y: 23), control: CGPoint(x: 20, y: 26.5))
        c.strokePath()
    }

    // MARK: 효과

    static func snowEmitter(width: CGFloat) -> SKEmitterNode {
        let e = SKEmitterNode()
        e.particleTexture = dot
        e.particleBirthRate = 0
        e.particleLifetime = 9
        e.particleLifetimeRange = 3
        e.particlePositionRange = CGVector(dx: width * 1.6, dy: 20)
        e.emissionAngle = -.pi / 2
        e.emissionAngleRange = 0.4
        e.particleSpeed = 60
        e.particleSpeedRange = 30
        e.particleScale = 0.45
        e.particleScaleRange = 0.35
        e.particleAlpha = 0.9
        e.particleAlphaRange = 0.2
        e.particleColor = .white
        e.particleColorBlendFactor = 1
        e.xAcceleration = -8
        return e
    }

    static func burst(color: UIColor, count: Int, speed: CGFloat, life: CGFloat) -> SKEmitterNode {
        let e = SKEmitterNode()
        e.particleTexture = spark
        e.numParticlesToEmit = count
        e.particleBirthRate = CGFloat(count) * 8
        e.particleLifetime = life
        e.particleLifetimeRange = life * 0.3
        e.emissionAngleRange = .pi * 2
        e.particleSpeed = speed
        e.particleSpeedRange = speed * 0.4
        e.particleScale = 0.5
        e.particleScaleSpeed = -0.3
        e.particleAlphaSpeed = -1 / life
        e.particleColor = color
        e.particleColorBlendFactor = 1
        e.particleBlendMode = .add
        e.yAcceleration = -60
        return e
    }
}
