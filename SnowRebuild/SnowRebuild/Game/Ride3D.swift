import CoreMotion
import SceneKit
import SwiftUI
import UIKit
import simd

/// 3D로 내 스키장 코스를 직접 타고 내려가는 모드.
/// 지형·나무·리프트·건물은 경영 화면과 같은 데이터로 만들고, 손님들도 그대로 돌아다닌다.
final class RideController: NSObject, ObservableObject {
    struct Result {
        var time: Double
        var coins: Int
        var coinTotal: Int
        var gates: Int
        var gateTotal: Int
        var tricks: Int
        var crashes: Int
        var score: Int
        var stars: Int
        var reward: Double
        var rewardLeft: Int
        var best: Double?
        var newBest: Bool
    }

    // 화면 표시
    @Published var speedKmh = 0
    @Published var time: Double = 0
    @Published var coins = 0
    @Published var gates = 0
    @Published var countdown: Int? = 3
    @Published var message: String?
    @Published var result: Result?
    @Published var tilt = false {
        didSet {
            if tilt { startMotion() } else { motion.stopDeviceMotionUpdates() }
        }
    }

    // 입력
    var steer: Double = 0
    var braking = false
    var jumpQueued = false

    let scene = SCNScene()
    let cameraNode = SCNNode()
    let slope: Slope
    let coinTotal: Int
    let gateTotal: Int
    private weak var store: GameStore?
    private let sim: ResortSim

    // 크기: 한 칸 = 12m, 높이 1 = 2.4m
    private let S: Float = 12
    private let V: Float = 2.4
    private let cols = Terrain.cols, rows = Terrain.rows

    // 플레이어 상태
    private var pos = SIMD2<Float>(0, 0)
    private var vel = SIMD2<Float>(0, 0)
    private var heading: Float = 0
    private var air: Float = 0
    private var vy: Float = 0
    private var spin: Float = 0
    private var crashT: Float = 0
    private var crashes = 0
    private var tricks = 0
    private var slowT: Float = 0
    private var rampCooldown: Float = 0
    private var started = false
    private var finished = false
    private var startTime: CFTimeInterval = 0
    private var countdownStart: CFTimeInterval = 0
    private var lastStamp: CFTimeInterval = 0
    private var hudTimer: Float = 0
    private var messageId = 0

    private let player = SCNNode()
    private let body = SCNNode()
    private var camPos = SIMD3<Float>(0, 0, 0)
    private var link: CADisplayLink?
    private let motion = CMMotionManager()
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let snowNode = SCNNode()
    private var snowSystem: SCNParticleSystem?

    private var trees: [Int: [SIMD2<Float>]] = [:]
    private var coinNodes: [(node: SCNNode, p: SIMD2<Float>, taken: Bool)] = []
    private var gateList: [(center: SIMD2<Float>, dir: SIMD2<Float>, perp: SIMD2<Float>, flags: [SCNNode], judged: Bool)] = []
    private var nextGate = 0
    private var rampTiles: Set<GridPos> = []
    private var guestNodes: [Int: SCNNode] = [:]
    private var jacketMats: [SCNMaterial] = []
    private let guestBody = SCNCapsule(capRadius: 0.32, height: 1.6)
    private let guestSkis = SCNBox(width: 0.5, height: 0.06, length: 1.6, chamferRadius: 0.03)
    private var endPoint = SIMD2<Float>(0, 0)

    init(store: GameStore, sim: ResortSim, slope: Slope) {
        self.store = store
        self.sim = sim
        self.slope = slope
        let gatesCount = Array(stride(from: 2, to: slope.path.count - 1, by: 3)).count
        gateTotal = gatesCount
        coinTotal = max(0, slope.path.count - 2)
        super.init()
        buildWorld()
        placePlayer()
        countdownStart = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion.stopDeviceMotionUpdates()
    }

    // MARK: 지형 높이

    private func gridHeight(_ gx: Double, _ gy: Double) -> Double {
        let t = sim.s.terrain
        let x = clamp(gx - 0.5, 0, Double(cols - 1)), y = clamp(gy - 0.5, 0, Double(rows - 1))
        let x0 = Int(x), y0 = Int(y)
        let x1 = min(cols - 1, x0 + 1), y1 = min(rows - 1, y0 + 1)
        let tx = x - Double(x0), ty = y - Double(y0)
        let a = t.height[y0 * cols + x0], b = t.height[y0 * cols + x1]
        let c = t.height[y1 * cols + x0], d = t.height[y1 * cols + x1]
        return lerp(lerp(a, b, tx), lerp(c, d, tx), ty)
    }

    private func ground(_ x: Float, _ z: Float) -> Float {
        Float(gridHeight(Double(x / S), Double(z / S))) * V
    }

    private func world(_ g: CGPoint, lift: Float = 0) -> SIMD3<Float> {
        let x = Float(g.x) * S, z = Float(g.y) * S
        return SIMD3(x, ground(x, z) + lift, z)
    }

    private func flat(_ g: GridPos) -> SIMD2<Float> {
        SIMD2(Float(g.c) + 0.5, Float(g.r) + 0.5) * S
    }

    // MARK: 세계 만들기

    private func buildWorld() {
        scene.background.contents = RideController.skyImage(night: sim.clock >= 17)
        scene.fogColor = UIColor(red: 0.82, green: 0.89, blue: 0.97, alpha: 1)
        let blizzard = sim.s.weather == .blizzard
        scene.fogStartDistance = blizzard ? 15 : 90
        scene.fogEndDistance = blizzard ? 110 : 420
        scene.fogDensityExponent = 1.5

        let night = sim.clock >= 17
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = night ? 260 : 520
        ambient.light?.color = UIColor(red: 0.85, green: 0.9, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(ambient)
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = night ? 250 : 950
        sun.light?.color = night ? UIColor(red: 0.6, green: 0.7, blue: 1, alpha: 1) : UIColor(red: 1, green: 0.97, blue: 0.9, alpha: 1)
        sun.eulerAngles = SCNVector3(-0.85, 0.6, 0)
        scene.rootNode.addChildNode(sun)

        scene.rootNode.addChildNode(buildTerrain())
        buildTrees()
        buildLifts()
        buildBuildings()
        buildCourse()
        buildPlayer()
        buildGuestAssets()

        let cam = SCNCamera()
        cam.fieldOfView = 70
        cam.zNear = 0.3
        cam.zFar = 900
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        if sim.s.weather.isSnowing {
            let ps = SCNParticleSystem()
            ps.particleImage = RideController.dotImage
            ps.birthRate = blizzard ? 2200 : (sim.s.weather == .powder ? 400 : 900)
            ps.particleLifeSpan = 4
            ps.particleSize = 0.07
            ps.particleColor = .white
            ps.emitterShape = SCNBox(width: 80, height: 1, length: 80, chamferRadius: 0)
            ps.birthLocation = .volume
            ps.particleVelocity = 4
            ps.emittingDirection = SCNVector3(0, -1, 0)
            ps.acceleration = SCNVector3(blizzard ? -9 : -1, -2, 0)
            ps.isLightingEnabled = false
            snowSystem = ps
            snowNode.addParticleSystem(ps)
            scene.rootNode.addChildNode(snowNode)
        }
    }

    private func buildTerrain() -> SCNNode {
        let t = sim.s.terrain
        let N = 4
        let w = cols * N + 1, h = rows * N + 1
        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var colors: [Float] = []
        verts.reserveCapacity(w * h)
        norms.reserveCapacity(w * h)
        colors.reserveCapacity(w * h * 3)

        // 코스 선분 (칸 단위)
        struct Seg { var a: SIMD2<Float>; var b: SIMD2<Float>; var diff: Difficulty; var mine: Bool }
        var segs: [Seg] = []
        for sl in sim.s.slopes {
            for i in 0..<(sl.path.count - 1) {
                let a = SIMD2(Float(sl.path[i].c) + 0.5, Float(sl.path[i].r) + 0.5)
                let b = SIMD2(Float(sl.path[i + 1].c) + 0.5, Float(sl.path[i + 1].r) + 0.5)
                segs.append(Seg(a: a, b: b, diff: sl.difficulty, mine: sl.id == slope.id))
            }
        }

        for j in 0..<h {
            for i in 0..<w {
                let gx = Double(i) / Double(N), gy = Double(j) / Double(N)
                let y = Float(gridHeight(gx, gy)) * V
                verts.append(SCNVector3(Float(gx) * S, y, Float(gy) * S))
                let e = 0.25
                let dx = Float(gridHeight(gx + e, gy) - gridHeight(gx - e, gy)) * V / (Float(2 * e) * S)
                let dz = Float(gridHeight(gx, gy + e) - gridHeight(gx, gy - e)) * V / (Float(2 * e) * S)
                let n = simd_normalize(SIMD3<Float>(-dx, 1, -dz))
                norms.append(SCNVector3(n.x, n.y, n.z))

                let tile = GridPos(min(cols - 1, Int(gx)), min(rows - 1, Int(gy)))
                var col: SIMD3<Float>
                switch t.kindAt(tile) {
                case .snow: col = SIMD3(0.95, 0.97, 1.0)
                case .forest: col = SIMD3(0.84, 0.89, 0.93)
                case .rock: col = SIMD3(0.48, 0.5, 0.55)
                case .base: col = SIMD3(0.8, 0.82, 0.87)
                }
                let p = SIMD2(Float(gx), Float(gy))
                var best: Float = 9
                var bestSeg: Seg?
                for s in segs {
                    let ab = s.b - s.a
                    let tt = min(1, max(0, simd_dot(p - s.a, ab) / max(0.0001, simd_dot(ab, ab))))
                    let d = simd_length(p - (s.a + ab * tt))
                    if d < best || (bestSeg?.mine == false && s.mine && d < 0.5) { best = d; bestSeg = s }
                }
                if let s = bestSeg, best < 0.5 {
                    let dc = s.diff.uiColor.simd
                    if best > 0.4 {
                        col = simd_mix(SIMD3(1, 1, 1), dc, SIMD3(repeating: s.mine ? 0.85 : 0.5))
                    } else {
                        col = simd_mix(SIMD3(1, 1, 1), dc, SIMD3(repeating: s.mine ? 0.12 : 0.06))
                    }
                }
                colors.append(contentsOf: [col.x, col.y, col.z])
            }
        }
        var idx: [UInt32] = []
        idx.reserveCapacity((w - 1) * (h - 1) * 6)
        for j in 0..<(h - 1) {
            for i in 0..<(w - 1) {
                let a = UInt32(j * w + i), b = UInt32((j + 1) * w + i), c = UInt32(j * w + i + 1), d = UInt32((j + 1) * w + i + 1)
                idx.append(contentsOf: [a, b, c, c, b, d])
            }
        }
        let colorData = colors.withUnsafeBufferPointer { Data(buffer: $0) }
        let colorSource = SCNGeometrySource(data: colorData, semantic: .color, vectorCount: w * h, usesFloatComponents: true,
                                            componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(normals: norms), colorSource],
                              elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        let m = SCNMaterial()
        m.diffuse.contents = UIColor.white
        m.lightingModel = .lambert
        m.isDoubleSided = true
        geo.materials = [m]
        return SCNNode(geometry: geo)
    }

    private func mat(_ c: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.lightingModel = .lambert
        return m
    }

    private func buildTrees() {
        let template = SCNNode()
        let trunk = SCNNode(geometry: SCNCylinder(radius: 0.3, height: 1.6))
        trunk.geometry?.materials = [mat(UIColor(red: 0.38, green: 0.25, blue: 0.16, alpha: 1))]
        trunk.position = SCNVector3(0, 0.8, 0)
        template.addChildNode(trunk)
        let greens = [UIColor(red: 0.1, green: 0.36, blue: 0.22, alpha: 1), UIColor(red: 0.14, green: 0.45, blue: 0.28, alpha: 1)]
        for k in 0..<2 {
            let cone = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: CGFloat(2.0 - Double(k) * 0.5), height: 3.4))
            cone.geometry?.materials = [mat(greens[k])]
            cone.position = SCNVector3(0, 2.6 + Float(k) * 1.6, 0)
            template.addChildNode(cone)
        }
        let cap = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.75, height: 1.1))
        cap.geometry?.materials = [mat(.white)]
        cap.position = SCNVector3(0, 5.75, 0)
        template.addChildNode(cap)

        let rockGeo = SCNSphere(radius: 1.6)
        rockGeo.segmentCount = 10
        rockGeo.materials = [mat(UIColor(red: 0.45, green: 0.47, blue: 0.52, alpha: 1))]

        let forest = SCNNode()
        let t = sim.s.terrain
        for r in 0..<rows {
            for c in 0..<cols {
                let kind = t.kindAt(GridPos(c, r))
                guard kind == .forest || kind == .rock else { continue }
                var rng = SplitMix(seed: UInt64(c * 7919 + r * 104_729 + 17))
                let count = kind == .forest ? 2 : 1
                for _ in 0..<count {
                    let s = Float(0.85 + rng.unit() * 0.35)
                    let jx = Float(rng.unit() - 0.5) * 0.6, jy = Float(rng.unit() - 0.5) * 0.6
                    let p = SIMD2((Float(c) + 0.5 + jx) * S, (Float(r) + 0.5 + jy) * S)
                    let node: SCNNode
                    if kind == .forest {
                        node = template.clone()
                        node.scale = SCNVector3(s, s, s)
                        trees[r * cols + c, default: []].append(p)
                    } else {
                        node = SCNNode(geometry: rockGeo)
                        node.scale = SCNVector3(s * 1.3, s * 0.6, s)
                        trees[r * cols + c, default: []].append(p)
                    }
                    node.simdPosition = SIMD3(p.x, ground(p.x, p.y) - 0.1, p.y)
                    forest.addChildNode(node)
                }
            }
        }
        scene.rootNode.addChildNode(forest.flattenedClone())
    }

    private func cylinder(from a: SIMD3<Float>, to b: SIMD3<Float>, radius: CGFloat, color: UIColor) -> SCNNode {
        let len = simd_length(b - a)
        let n = SCNNode(geometry: SCNCylinder(radius: radius, height: CGFloat(len)))
        n.geometry?.materials = [mat(color)]
        n.simdPosition = (a + b) / 2
        let dir = simd_normalize(b - a)
        let up: SIMD3<Float> = abs(dir.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)
        n.simdLook(at: b, up: up, localFront: SIMD3(0, 1, 0))
        return n
    }

    private func buildLifts() {
        let lifts = SCNNode()
        for l in sim.s.lifts {
            let a = world(l.bottom.center), b = world(l.top.center)
            let col = l.old ? UIColor(red: 0.55, green: 0.36, blue: 0.22, alpha: 1) : l.kind.uiColor
            for p in [a, b] {
                let st = SCNNode(geometry: SCNBox(width: 6, height: 3.5, length: 6, chamferRadius: 0.4))
                st.geometry?.materials = [mat(col)]
                st.simdPosition = p + SIMD3(0, 1.6, 0)
                lifts.addChildNode(st)
                let roof = SCNNode(geometry: SCNPyramid(width: 7, height: 2, length: 7))
                roof.geometry?.materials = [mat(.white)]
                roof.simdPosition = p + SIMD3(0, 3.3, 0)
                lifts.addChildNode(roof)
            }
            if l.kind == .carpet {
                let n = max(2, Int(l.length * 2))
                for i in 0..<n {
                    let p0 = world(lerpPoint(l.bottom.center, l.top.center, Double(i) / Double(n)), lift: 0.15)
                    let p1 = world(lerpPoint(l.bottom.center, l.top.center, Double(i + 1) / Double(n)), lift: 0.15)
                    lifts.addChildNode(cylinder(from: p0, to: p1, radius: 0.6, color: UIColor(white: 0.35, alpha: 1)))
                }
                continue
            }
            let d = sim.liftDir(l)
            let perp = SIMD3<Float>(Float(-d.dy), 0, Float(d.dx)) * 1.4
            let towers = max(2, Int(l.length / 2.5))
            var tops: [SIMD3<Float>] = []
            for i in 0...towers {
                let g = lerpPoint(l.bottom.center, l.top.center, Double(i) / Double(towers))
                let base = world(g)
                let tower = SCNNode(geometry: SCNCylinder(radius: 0.3, height: 8))
                tower.geometry?.materials = [mat(UIColor(white: 0.4, alpha: 1))]
                tower.simdPosition = base + SIMD3(0, 4, 0)
                lifts.addChildNode(tower)
                let arm = SCNNode(geometry: SCNBox(width: 3.4, height: 0.3, length: 0.3, chamferRadius: 0))
                arm.geometry?.materials = [mat(UIColor(white: 0.4, alpha: 1))]
                arm.simdPosition = base + SIMD3(0, 8, 0)
                arm.simdEulerAngles = SIMD3(0, atan2(Float(d.dx), Float(d.dy)) + .pi / 2, 0)
                lifts.addChildNode(arm)
                tops.append(base + SIMD3(0, 8, 0))
            }
            for i in 0..<(tops.count - 1) {
                for side: Float in [1, -1] {
                    lifts.addChildNode(cylinder(from: tops[i] + perp * side, to: tops[i + 1] + perp * side, radius: 0.05, color: .darkGray))
                }
            }
        }
        scene.rootNode.addChildNode(lifts.flattenedClone())
    }

    private func buildBuildings() {
        for b in sim.s.buildings {
            let p = world(b.pos.center)
            let node = SCNNode()
            node.simdPosition = p
            switch b.kind {
            case .snowmaker:
                let pole = SCNNode(geometry: SCNCylinder(radius: 0.15, height: 4))
                pole.geometry?.materials = [mat(.darkGray)]
                pole.position = SCNVector3(0, 2, 0)
                node.addChildNode(pole)
                let gun = SCNNode(geometry: SCNCylinder(radius: 0.6, height: 1.2))
                gun.geometry?.materials = [mat(.systemYellow)]
                gun.position = SCNVector3(0, 4.2, 0)
                gun.eulerAngles = SCNVector3(0.9, 0, 0)
                node.addChildNode(gun)
            case .lights:
                let pole = SCNNode(geometry: SCNCylinder(radius: 0.2, height: 9))
                pole.geometry?.materials = [mat(.darkGray)]
                pole.position = SCNVector3(0, 4.5, 0)
                node.addChildNode(pole)
                let lamp = SCNNode(geometry: SCNBox(width: 1.6, height: 0.6, length: 0.8, chamferRadius: 0.1))
                let lm = mat(.white)
                lm.emission.contents = UIColor(red: 1, green: 0.9, blue: 0.6, alpha: 1)
                lamp.geometry?.materials = [lm]
                lamp.position = SCNVector3(0, 9.2, 0)
                node.addChildNode(lamp)
                if sim.clock >= 16.5 {
                    let light = SCNLight()
                    light.type = .omni
                    light.intensity = 900
                    light.attenuationStartDistance = 5
                    light.attenuationEndDistance = 60
                    light.color = UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1)
                    lamp.light = light
                }
            case .snowpark:
                let ramp = SCNNode(geometry: SCNBox(width: 6, height: 1.4, length: 5, chamferRadius: 0.3))
                ramp.geometry?.materials = [mat(UIColor(red: 0.9, green: 0.95, blue: 1, alpha: 1))]
                ramp.position = SCNVector3(0, 0.3, 0)
                ramp.eulerAngles = SCNVector3(-0.25, 0, 0)
                node.addChildNode(ramp)
                rampTiles.insert(b.pos)
            default:
                let house = SCNNode(geometry: SCNBox(width: 8, height: 5, length: 8, chamferRadius: 0.3))
                house.geometry?.materials = [mat(UIColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 1))]
                house.position = SCNVector3(0, 2.5, 0)
                node.addChildNode(house)
                let roof = SCNNode(geometry: SCNPyramid(width: 9.5, height: 3.5, length: 9.5))
                roof.geometry?.materials = [mat(b.kind == .patrol ? .systemRed : UIColor(red: 0.6, green: 0.25, blue: 0.2, alpha: 1))]
                roof.position = SCNVector3(0, 5, 0)
                node.addChildNode(roof)
            }
            let sign = SCNNode(geometry: SCNPlane(width: 3, height: 3))
            let sm = SCNMaterial()
            sm.diffuse.contents = RideController.emojiImage(b.kind.emoji)
            sm.lightingModel = .constant
            sm.isDoubleSided = true
            sign.geometry?.materials = [sm]
            sign.position = SCNVector3(0, b.kind == .snowpark ? 4 : 11, 0)
            sign.constraints = [SCNBillboardConstraint()]
            node.addChildNode(sign)
            scene.rootNode.addChildNode(node)
        }
    }

    private func buildCourse() {
        let path = slope.path
        let color = slope.difficulty.uiColor
        // 깃발 문
        for i in stride(from: 2, to: path.count - 1, by: 3) {
            let c = flat(path[i])
            let dir = simd_normalize(flat(path[i + 1]) - flat(path[i - 1]))
            let perp = SIMD2(-dir.y, dir.x)
            var flags: [SCNNode] = []
            for side: Float in [1, -1] {
                let p = c + perp * 4.8 * side
                let pole = SCNNode(geometry: SCNCylinder(radius: 0.09, height: 2.6))
                pole.geometry?.materials = [mat(.white)]
                pole.simdPosition = SIMD3(p.x, ground(p.x, p.y) + 1.3, p.y)
                scene.rootNode.addChildNode(pole)
                let flag = SCNNode(geometry: SCNPlane(width: 1.1, height: 0.8))
                let fm = mat(color)
                fm.isDoubleSided = true
                fm.lightingModel = .constant
                flag.geometry?.materials = [fm]
                flag.simdPosition = SIMD3(p.x - perp.x * 0.55 * side, ground(p.x, p.y) + 2.15, p.y - perp.y * 0.55 * side)
                flag.simdEulerAngles = SIMD3(0, atan2(perp.x, perp.y) + .pi / 2, 0)
                scene.rootNode.addChildNode(flag)
                flags.append(flag)
            }
            gateList.append((center: c, dir: dir, perp: perp, flags: flags, judged: false))
        }
        // 눈꽃 코인
        let coinImg = RideController.emojiImage("❄️")
        for i in 1..<(path.count - 1) {
            let c = flat(path[i])
            let dir = simd_normalize(flat(path[i + 1]) - flat(path[i - 1]))
            let perp = SIMD2(-dir.y, dir.x)
            let p = c + perp * Float(sin(Double(i) * 1.3)) * 3
            let n = SCNNode(geometry: SCNPlane(width: 1.5, height: 1.5))
            let m = SCNMaterial()
            m.diffuse.contents = coinImg
            m.lightingModel = .constant
            m.isDoubleSided = true
            n.geometry?.materials = [m]
            n.simdPosition = SIMD3(p.x, ground(p.x, p.y) + 1.2, p.y)
            n.constraints = [SCNBillboardConstraint()]
            n.runAction(.repeatForever(.sequence([.moveBy(x: 0, y: 0.4, z: 0, duration: 0.6), .moveBy(x: 0, y: -0.4, z: 0, duration: 0.6)])))
            scene.rootNode.addChildNode(n)
            coinNodes.append((node: n, p: p, taken: false))
        }
        // 출발·도착 문
        endPoint = flat(slope.end)
        let last = path.count >= 2 ? flat(path[path.count - 2]) : endPoint - SIMD2(0, S)
        let edir = simd_normalize(endPoint - last)
        let eperp = SIMD2(-edir.y, edir.x)
        for side: Float in [1, -1] {
            let p = endPoint + eperp * 6 * side
            let pole = SCNNode(geometry: SCNCylinder(radius: 0.25, height: 5))
            pole.geometry?.materials = [mat(.systemRed)]
            pole.simdPosition = SIMD3(p.x, ground(p.x, p.y) + 2.5, p.y)
            scene.rootNode.addChildNode(pole)
        }
        let banner = SCNNode(geometry: SCNPlane(width: 12, height: 2.4))
        let bm = SCNMaterial()
        bm.diffuse.contents = RideController.bannerImage("🏁 도착 FINISH")
        bm.lightingModel = .constant
        bm.isDoubleSided = true
        banner.geometry?.materials = [bm]
        banner.simdPosition = SIMD3(endPoint.x, ground(endPoint.x, endPoint.y) + 5, endPoint.y)
        banner.simdEulerAngles = SIMD3(0, atan2(edir.x, edir.y) + .pi, 0)
        scene.rootNode.addChildNode(banner)
    }

    private func buildPlayer() {
        let jacket = mat(UIColor(red: 1, green: 0.45, blue: 0.1, alpha: 1))
        for x: Float in [-0.2, 0.2] {
            let ski = SCNNode(geometry: SCNBox(width: 0.14, height: 0.06, length: 1.8, chamferRadius: 0.03))
            ski.geometry?.materials = [mat(UIColor(red: 0.1, green: 0.2, blue: 0.5, alpha: 1))]
            ski.position = SCNVector3(x, 0.04, 0)
            body.addChildNode(ski)
            let leg = SCNNode(geometry: SCNCapsule(capRadius: 0.12, height: 0.85))
            leg.geometry?.materials = [mat(UIColor(white: 0.15, alpha: 1))]
            leg.position = SCNVector3(x * 0.8, 0.45, 0)
            body.addChildNode(leg)
        }
        let torso = SCNNode(geometry: SCNCapsule(capRadius: 0.27, height: 0.95))
        torso.geometry?.materials = [jacket]
        torso.position = SCNVector3(0, 1.15, 0.05)
        torso.eulerAngles = SCNVector3(0.25, 0, 0)
        body.addChildNode(torso)
        let head = SCNNode(geometry: SCNSphere(radius: 0.2))
        head.geometry?.materials = [mat(UIColor(red: 0.98, green: 0.84, blue: 0.7, alpha: 1))]
        head.position = SCNVector3(0, 1.75, 0.15)
        body.addChildNode(head)
        let helmet = SCNNode(geometry: SCNSphere(radius: 0.23))
        helmet.geometry?.materials = [mat(.white)]
        helmet.position = SCNVector3(0, 1.82, 0.12)
        helmet.scale = SCNVector3(1, 0.8, 1)
        body.addChildNode(helmet)
        let goggle = SCNNode(geometry: SCNBox(width: 0.34, height: 0.1, length: 0.08, chamferRadius: 0.03))
        let gm = mat(UIColor(red: 1, green: 0.75, blue: 0.1, alpha: 1))
        gm.lightingModel = .constant
        goggle.geometry?.materials = [gm]
        goggle.position = SCNVector3(0, 1.77, 0.34)
        body.addChildNode(goggle)
        for x: Float in [-0.42, 0.42] {
            let pole = SCNNode(geometry: SCNCylinder(radius: 0.025, height: 1.3))
            pole.geometry?.materials = [mat(.lightGray)]
            pole.position = SCNVector3(x, 0.75, -0.25)
            pole.eulerAngles = SCNVector3(-0.5, 0, 0)
            body.addChildNode(pole)
        }
        player.addChildNode(body)
        scene.rootNode.addChildNode(player)
    }

    private func buildGuestAssets() {
        jacketMats = Palette.jackets.map { mat($0) }
        guestSkis.materials = [mat(UIColor(white: 0.15, alpha: 1))]
    }

    private func placePlayer() {
        let path = slope.path
        pos = flat(path[0])
        let next = path.count > 1 ? flat(path[1]) : pos + SIMD2(0, S)
        let d = next - pos
        heading = atan2(d.x, d.y)
        vel = .zero
        updatePlayerNode()
        let fwd = SIMD3(sin(heading), 0, cos(heading))
        camPos = SIMD3(pos.x, ground(pos.x, pos.y), pos.y) - fwd * 8 + SIMD3(0, 4, 0)
        updateCamera(1)
    }

    // MARK: 매 프레임

    @objc private func frame(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = Float(lastStamp == 0 ? 1.0 / 60 : min(1.0 / 20, now - lastStamp))
        lastStamp = now

        if let store, store.report == nil, !sim.dayEnded {
            sim.step(Double(dt))
        }
        updateGuests()

        if !started {
            let left = 3 - Int(now - countdownStart)
            if left <= 0 {
                started = true
                countdown = nil
                startTime = now
                say("출발! 🎿")
            } else if countdown != left {
                countdown = left
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            updateCamera(dt)
            return
        }
        if finished {
            vel *= exp(-2 * dt)
            pos += vel * dt
            updatePlayerNode()
            updateCamera(dt)
            return
        }

        if tilt, let g = motion.deviceMotion?.gravity {
            steer = clamp(g.x * 2.2, -1, 1)
        }
        physics(dt)
        checkTrees()
        checkCoinsAndGates()
        checkFinish(now)
        updatePlayerNode()
        updateCamera(dt)

        hudTimer += dt
        if hudTimer > 0.1 {
            hudTimer = 0
            speedKmh = Int(simd_length(vel) * 3.6)
            time = now - startTime
        }
    }

    private func physics(_ dt: Float) {
        if crashT > 0 {
            crashT -= dt
            vel *= exp(-6 * dt)
            pos += vel * dt
            if crashT <= 0 {
                body.simdEulerAngles = .zero
                // 가장 가까운 코스 쪽 아래 방향으로 다시 세운다
                let i = nearestPathIndex()
                let path = slope.path
                let a = flat(path[i]), b = flat(path[min(path.count - 1, i + 1)])
                let d = b - a
                if simd_length(d) > 0.1 { heading = atan2(d.x, d.y) }
            }
            return
        }
        rampCooldown -= dt
        let eps: Float = 0.6
        let gx = (ground(pos.x + eps, pos.y) - ground(pos.x - eps, pos.y)) / (2 * eps)
        let gz = (ground(pos.x, pos.y + eps) - ground(pos.x, pos.y - eps)) / (2 * eps)
        let G = SIMD2(gx, gz)
        var d = SIMD2(sin(heading), cos(heading))

        if air <= 0 {
            heading += Float(steer) * 1.9 * dt
            d = SIMD2(sin(heading), cos(heading))
            let gScale: Float = -9.8 / sqrt(1 + simd_dot(G, G)) * dt
            vel += G * gScale
            var along = simd_dot(vel, d)
            var lat = vel - along * d
            lat *= exp(-5 * dt)
            if braking {
                along *= exp(-1.8 * dt)
                lat *= exp(-3 * dt)
            }
            along -= (along > 0 ? 1 : -1) * min(abs(along), 0.6 * dt)
            along -= 0.008 * along * abs(along) * dt
            if along < 0 { along *= exp(-3 * dt) }
            if along < 2.5 && !braking { along += 2.2 * dt }
            vel = along * d + lat

            let tile = GridPos(Int(pos.x / S), Int(pos.y / S))
            if rampTiles.contains(tile) && rampCooldown <= 0 && simd_length(vel) > 6 {
                vy = 6 + simd_length(vel) * 0.18
                air = 0.01
                rampCooldown = 2
                say("점프! 회전하려면 좌우로 밀어요 🌀")
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } else if jumpQueued {
                vy = 4.6
                air = 0.01
            }
            jumpQueued = false
        } else {
            vy -= 9.8 * dt
            air += vy * dt
            spin += Float(steer) * 7 * dt
            vel *= exp(-0.05 * dt)
            if air <= 0 {
                air = 0
                vy = 0
                let half = Int((abs(spin) + 0.6) / .pi)
                let rest = abs(spin) - Float(half) * .pi
                if half >= 1 && abs(rest) < 1.0 {
                    tricks += half
                    say("\(half * 180)° 성공! +\(half * 150)점 🤩")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else if half >= 1 || abs(spin) > 1.0 {
                    crash("착지 실패! 💫")
                }
                spin = 0
            }
        }

        pos += vel * dt
        let minX: Float = 0.4 * S, maxX = (Float(cols) - 0.4) * S
        if pos.x < minX { pos.x = minX; vel.x = max(0, vel.x) }
        if pos.x > maxX { pos.x = maxX; vel.x = min(0, vel.x) }
        if pos.y < 0.4 * S { pos.y = 0.4 * S; vel.y = max(0, vel.y) }
        if pos.y > (Float(rows) - 0.3) * S { pos.y = (Float(rows) - 0.3) * S; vel.y = min(0, vel.y) }

        if simd_length(vel) < 0.8 {
            slowT += dt
            if slowT > 3 {
                slowT = 0
                say("내리막 쪽으로 방향을 돌려 보세요 ↘️")
            }
        } else {
            slowT = 0
        }
    }

    private func crash(_ text: String) {
        crashT = 1.4
        crashes += 1
        air = 0
        vy = 0
        spin = 0
        body.simdEulerAngles = SIMD3(0, 0, 1.4)
        say(text)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    private func checkTrees() {
        guard crashT <= 0, air < 3 else { return }
        let c = Int(pos.x / S), r = Int(pos.y / S)
        for dr in -1...1 {
            for dc in -1...1 {
                let cc = c + dc, rr = r + dr
                guard cc >= 0, cc < cols, rr >= 0, rr < rows, let list = trees[rr * cols + cc] else { continue }
                for t in list where simd_length(t - pos) < 1.5 {
                    if simd_length(vel) > 3 {
                        crash("나무에 쿵! 🌲💥")
                        vel = (pos - t) * 1.5
                    } else {
                        pos = t + simd_normalize(pos - t + SIMD2(0.001, 0)) * 1.5
                    }
                    return
                }
            }
        }
    }

    private func checkCoinsAndGates() {
        let y = ground(pos.x, pos.y) + air
        for i in coinNodes.indices where !coinNodes[i].taken {
            let n = coinNodes[i]
            if simd_length(n.p - pos) < 2.3 && abs(y - n.node.simdPosition.y) < 3 {
                coinNodes[i].taken = true
                coins += 1
                n.node.removeAllActions()
                n.node.runAction(.sequence([.group([.scale(to: 2, duration: 0.2), .fadeOut(duration: 0.2)]), .removeFromParentNode()]))
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
        while nextGate < gateList.count {
            let g = gateList[nextGate]
            let rel = pos - g.center
            guard simd_dot(rel, g.dir) > 0 else { break }
            let ok = abs(simd_dot(rel, g.perp)) < 5.2
            gateList[nextGate].judged = true
            let col = ok ? UIColor.systemGreen : UIColor.gray
            for f in g.flags { f.geometry?.firstMaterial?.diffuse.contents = col }
            if ok {
                gates += 1
            } else if simd_length(rel) < 30 {
                say("깃발 문을 놓쳤어요")
            }
            nextGate += 1
        }
    }

    private func checkFinish(_ now: CFTimeInterval) {
        let atEnd = simd_length(pos - endPoint) < 0.9 * S
        let atBase = pos.y / S > Float(Terrain.baseTop) + 0.6
        guard atEnd || atBase else { return }
        finished = true
        let t = now - startTime
        time = t
        speedKmh = 0
        let parTime = Double(slope.path.count) * Double(S) / 13
        var score = coins * 100 + gates * 50 + tricks * 150 - crashes * 100
        score += max(0, Int((parTime - t) * 20))
        score = max(0, score)
        var stars = 1
        if coinTotal > 0 ? Double(coins) / Double(coinTotal) >= 0.6 : true,
           gateTotal > 0 ? Double(gates) / Double(gateTotal) >= 0.6 : true { stars += 1 }
        if crashes == 0 && t <= parTime { stars += 1 }

        var reward = 0.0
        if sim.ridesToday < 3 {
            sim.ridesToday += 1
            reward = Double(coins * 10 + gates * 5 + tricks * 20)
            sim.s.money += reward
            sim.stats.bonus += reward
            sim.s.hype += 0.02
        }
        let key = String(slope.id)
        var runs = sim.s.bestRuns ?? [:]
        let old = runs[key]
        let newBest = old == nil || t < old!
        if newBest { runs[key] = t }
        sim.s.bestRuns = runs
        result = Result(time: t, coins: coins, coinTotal: coinTotal, gates: gates, gateTotal: gateTotal, tricks: tricks,
                        crashes: crashes, score: score, stars: stars, reward: reward, rewardLeft: max(0, 3 - sim.ridesToday),
                        best: old, newBest: newBest)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        store?.refreshHUD()
    }

    private func nearestPathIndex() -> Int {
        var best = 0
        var bestD = Float.greatestFiniteMagnitude
        for (i, p) in slope.path.enumerated() {
            let d = simd_length(flat(p) - pos)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    private func say(_ text: String) {
        message = text
        messageId += 1
        let id = messageId
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.messageId == id else { return }
            self.message = nil
        }
    }

    // MARK: 그리기

    private func updatePlayerNode() {
        let y = ground(pos.x, pos.y) + air
        player.simdPosition = SIMD3(pos.x, y, pos.y)
        player.simdEulerAngles = SIMD3(0, heading + spin, 0)
        if crashT <= 0 {
            // 경사에 맞춰 앞뒤로 기울이고, 도는 쪽으로 몸을 눕힌다
            let ahead = SIMD2(sin(heading), cos(heading))
            let pitch = atan((ground(pos.x + ahead.x, pos.y + ahead.y) - ground(pos.x - ahead.x, pos.y - ahead.y)) / 2)
            body.simdEulerAngles = SIMD3(-pitch, 0, -Float(steer) * 0.45 * (air > 0 ? 0.3 : 1))
        }
        snowNode.simdPosition = SIMD3(pos.x, y + 18, pos.y + 15)
    }

    private func updateCamera(_ dt: Float) {
        let fwd = SIMD3(sin(heading), 0, cos(heading))
        let p = SIMD3(pos.x, ground(pos.x, pos.y) + air * 0.6, pos.y)
        var target = p - fwd * 8 + SIMD3(0, 4.2, 0)
        let gy = ground(target.x, target.z) + 2
        if target.y < gy { target.y = gy }
        let k = 1 - exp(-4 * dt)
        camPos += (target - camPos) * k
        cameraNode.simdPosition = camPos
        cameraNode.simdLook(at: p + fwd * 6 + SIMD3(0, 0.5, 0))
    }

    private func updateGuests() {
        var seen = Set<Int>()
        for sk in sim.skiers.values {
            if case .gone = sk.phase { continue }
            if case .resting = sk.phase { continue }
            seen.insert(sk.id)
            let node: SCNNode
            if let n = guestNodes[sk.id] {
                node = n
            } else {
                node = SCNNode()
                let b = SCNNode(geometry: guestBody)
                b.geometry = guestBody.copy() as? SCNGeometry
                b.geometry?.materials = [sk.isVIP ? mat(Palette.vip) : jacketMats[sk.jacket % jacketMats.count]]
                b.position = SCNVector3(0, 1.0, 0)
                node.addChildNode(b)
                let s = SCNNode(geometry: guestSkis)
                s.position = SCNVector3(0, 0.05, 0)
                s.name = "skis"
                node.addChildNode(s)
                scene.rootNode.addChildNode(node)
                guestNodes[sk.id] = node
            }
            var lift: Float = 0
            var walking = false
            switch sk.phase {
            case .riding: lift = 6.5
            case .walking: walking = true
            default: break
            }
            node.simdPosition = world(sk.pos, lift: lift)
            let h = sk.heading
            node.simdEulerAngles = SIMD3(0, Float(atan2(cos(h), sin(h))), 0)
            node.childNode(withName: "skis", recursively: false)?.isHidden = walking
            node.simdScale = sk.jump > 0 ? SIMD3(repeating: 1.3) : SIMD3(repeating: 1)
        }
        for (id, n) in guestNodes where !seen.contains(id) {
            n.removeFromParentNode()
            guestNodes[id] = nil
        }
    }

    private func startMotion() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates()
    }

    // MARK: 그림

    static let dotImage: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
        UIColor.white.setFill()
        ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 16, height: 16))
    }

    static func emojiImage(_ s: String) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128)).image { _ in
            let a = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: 100)])
            let sz = a.size()
            a.draw(at: CGPoint(x: (128 - sz.width) / 2, y: (128 - sz.height) / 2))
        }
    }

    static func bannerImage(_ s: String) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 512, height: 102)).image { ctx in
            UIColor(red: 0.85, green: 0.15, blue: 0.2, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 102))
            let a = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: 56, weight: .heavy), .foregroundColor: UIColor.white])
            let sz = a.size()
            a.draw(at: CGPoint(x: (512 - sz.width) / 2, y: (102 - sz.height) / 2))
        }
    }

    static func skyImage(night: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 256)).image { ctx in
            let top = night ? UIColor(red: 0.05, green: 0.07, blue: 0.2, alpha: 1) : UIColor(red: 0.25, green: 0.5, blue: 0.92, alpha: 1)
            let bottom = night ? UIColor(red: 0.25, green: 0.28, blue: 0.45, alpha: 1) : UIColor(red: 0.82, green: 0.89, blue: 0.97, alpha: 1)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        }
    }
}

extension UIColor {
    var simd: SIMD3<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return SIMD3(Float(r), Float(g), Float(b))
    }
}
