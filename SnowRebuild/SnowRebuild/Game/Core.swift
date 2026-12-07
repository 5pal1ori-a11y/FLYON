import Foundation
import CoreGraphics

// MARK: - 격자 좌표

/// 지도 칸 좌표. c는 왼쪽→오른쪽, r은 정상(0)→아래(rows-1).
struct GridPos: Hashable, Codable {
    var c: Int
    var r: Int

    init(_ c: Int, _ r: Int) {
        self.c = c
        self.r = r
    }

    /// 칸 가운데의 연속 좌표(칸 단위)
    var center: CGPoint { CGPoint(x: Double(c) + 0.5, y: Double(r) + 0.5) }

    func dist(_ o: GridPos) -> Double {
        let dc = Double(c - o.c), dr = Double(r - o.r)
        return (dc * dc + dr * dr).squareRoot()
    }

    func isNeighbor(_ o: GridPos) -> Bool {
        self != o && abs(c - o.c) <= 1 && abs(r - o.r) <= 1
    }
}

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

func lerpPoint(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
    CGPoint(x: lerp(Double(a.x), Double(b.x), t), y: lerp(Double(a.y), Double(b.y), t))
}

func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
    let dx = Double(a.x - b.x), dy = Double(a.y - b.y)
    return (dx * dx + dy * dy).squareRoot()
}

func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, v)) }

/// 점 p에서 선분 ab까지의 거리
func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
    let abx = Double(b.x - a.x), aby = Double(b.y - a.y)
    let len2 = abx * abx + aby * aby
    if len2 < 1e-9 { return distance(p, a) }
    let t = clamp((Double(p.x - a.x) * abx + Double(p.y - a.y) * aby) / len2, 0, 1)
    return distance(p, CGPoint(x: Double(a.x) + abx * t, y: Double(a.y) + aby * t))
}

// MARK: - 난수

/// 시드가 같으면 같은 지도가 나오는 난수 (SplitMix64)
struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double {
        Double(next() >> 11) / 9_007_199_254_740_992.0
    }
}

// MARK: - 지형

enum TileKind: Int, Codable {
    case snow, forest, rock, base
}

/// 산 지형. 위(정상)가 높고 아래(베이스)가 낮다. 열마다 경사가 달라 초급~최상급 코스 자리가 생긴다.
struct Terrain: Codable {
    static let cols = 20
    static let rows = 34
    static let baseRows = 4

    var height: [Double]
    var kind: [TileKind]

    static var baseTop: Int { rows - baseRows }

    init(seed: UInt64) {
        var rng = SplitMix(seed: seed)
        let cols = Terrain.cols, rows = Terrain.rows
        let broad = Terrain.noiseField(&rng, step: 6)
        let fine = Terrain.noiseField(&rng, step: 3)
        let woods = Terrain.noiseField(&rng, step: 4)
        let rocks = Terrain.noiseField(&rng, step: 2)
        let flip = rng.unit() < 0.5

        var grad = [Double](repeating: 1, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let i = r * cols + c
                let side = Double(flip ? (cols - 1 - c) : c) / Double(cols - 1)
                var g = 0.9 + 4.0 * (broad[i] * 0.65 + fine[i] * 0.35) + (-0.5 + 1.8 * side)
                g = clamp(g, 0.7, 6.8)
                if r >= Terrain.baseTop { g = 0.25 }
                if r == Terrain.baseTop - 1 { g = min(g, 1.8) }
                grad[i] = g
            }
        }
        var h = [Double](repeating: 0, count: cols * rows)
        for c in 0..<cols {
            var acc = 0.0
            for r in stride(from: rows - 1, through: 0, by: -1) {
                acc += grad[r * cols + c]
                h[r * cols + c] = acc
            }
        }
        var k = [TileKind](repeating: .snow, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let i = r * cols + c
                if r >= Terrain.baseTop {
                    k[i] = .base
                } else if grad[i] > 5.5 && rocks[i] > 0.4 {
                    k[i] = .rock
                } else if r > 1 && woods[i] > 0.47 {
                    k[i] = .forest
                }
            }
        }
        height = h
        kind = k
    }

    private static func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    private static func noiseField(_ rng: inout SplitMix, step: Int) -> [Double] {
        let cols = Terrain.cols, rows = Terrain.rows
        let gw = cols / step + 2, gh = rows / step + 2
        var g = [Double]()
        g.reserveCapacity(gw * gh)
        for _ in 0..<(gw * gh) { g.append(rng.unit()) }
        var out = [Double](repeating: 0, count: cols * rows)
        for r in 0..<rows {
            for c in 0..<cols {
                let fx = Double(c) / Double(step), fy = Double(r) / Double(step)
                let x0 = Int(fx), y0 = Int(fy)
                let tx = smooth(fx - Double(x0)), ty = smooth(fy - Double(y0))
                let a = g[y0 * gw + x0], b = g[y0 * gw + x0 + 1]
                let cc = g[(y0 + 1) * gw + x0], d = g[(y0 + 1) * gw + x0 + 1]
                out[r * cols + c] = lerp(lerp(a, b, tx), lerp(cc, d, tx), ty)
            }
        }
        return out
    }

    func inBounds(_ p: GridPos) -> Bool {
        p.c >= 0 && p.c < Terrain.cols && p.r >= 0 && p.r < Terrain.rows
    }

    func h(_ p: GridPos) -> Double { height[p.r * Terrain.cols + p.c] }

    func kindAt(_ p: GridPos) -> TileKind { kind[p.r * Terrain.cols + p.c] }

    mutating func setKind(_ p: GridPos, _ k: TileKind) { kind[p.r * Terrain.cols + p.c] = k }

    func isBase(_ p: GridPos) -> Bool { p.r >= Terrain.baseTop }

    /// 베이스 바로 위 한 줄까지 베이스와 이어진 것으로 본다
    func nearBase(_ p: GridPos) -> Bool { p.r >= Terrain.baseTop - 1 }

    /// 연속 좌표를 칸으로
    static func tile(at p: CGPoint) -> GridPos {
        GridPos(Int(floor(Double(p.x))), Int(floor(Double(p.y))))
    }

    /// 두 칸 사이 경사(한 칸 거리당 낙차). 오르막이면 음수.
    func steepness(_ a: GridPos, _ b: GridPos) -> Double {
        (h(a) - h(b)) / a.dist(b)
    }
}
