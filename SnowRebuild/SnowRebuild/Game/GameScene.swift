import SpriteKit
import UIKit

final class SkierNode: SKNode {
    let skis = SKSpriteNode(texture: Art.skis)
    let body: SKSpriteNode
    let bubble = SKLabelNode()

    init(_ sk: Skier) {
        body = SKSpriteNode(texture: Art.body(sk.jacket, vip: sk.isVIP))
        super.init()
        let T = Art.tile
        skis.size = CGSize(width: T * 0.26, height: T * 0.5)
        body.size = CGSize(width: T * 0.42, height: T * 0.42)
        body.zPosition = 1
        addChild(skis)
        addChild(body)
        bubble.fontSize = T * 0.42
        bubble.verticalAlignmentMode = .bottom
        bubble.position = CGPoint(x: 0, y: T * 0.22)
        bubble.zPosition = 2
        bubble.isHidden = true
        addChild(bubble)
        if sk.isVIP {
            let star = SKLabelNode(text: "⭐")
            star.fontSize = T * 0.3
            star.position = CGPoint(x: T * 0.2, y: T * 0.05)
            star.zPosition = 2
            addChild(star)
        }
    }

    required init?(coder aDecoder: NSCoder) { fatalError() }
}

final class GameScene: SKScene, UIGestureRecognizerDelegate {
    weak var store: GameStore?
    let T = Art.tile

    private let world = SKNode()
    private let terrainNode = SKSpriteNode()
    private let treeLayer = SKNode()
    private let slopeLayer = SKNode()
    private let buildingLayer = SKNode()
    private let liftLayer = SKNode()
    private let chairLayer = SKNode()
    private let skierLayer = SKNode()
    private let markLayer = SKNode()
    private let previewLayer = SKNode()
    private let glowLayer = SKNode()
    private let night = SKSpriteNode(color: UIColor(red: 0.04, green: 0.07, blue: 0.24, alpha: 1), size: .zero)
    private let cam = SKCameraNode()
    private let snow = Art.snowEmitter(width: 500)
    private let draftNode = SKShapeNode()
    private let draftLabel = SKLabelNode()
    private let selectRing = SKShapeNode(circleOfRadius: Art.tile * 0.42)

    private var skierNodes: [Int: SkierNode] = [:]
    private var chairs: [Int: [SKNode]] = [:]
    private var brokenMarks: [Int: SKNode] = [:]
    private var yetiNode: SKSpriteNode?
    private var builtStructure = -1
    private var builtTerrain = -1
    private var builtUI = -1
    private var lastTime: TimeInterval = 0
    private var weatherShown: Weather?

    private var draft: [GridPos] = []
    private var drawing = false
    private var liftFirst: GridPos?
    private var lastHint: TimeInterval = 0

    private var pan: UIPanGestureRecognizer?
    private var pinch: UIPinchGestureRecognizer?
    private var tapper: UITapGestureRecognizer?
    private var pinchStart: CGFloat = 1
    private var placedCamera = false

    private var worldW: CGFloat { CGFloat(Terrain.cols) * T }
    private var worldH: CGFloat { CGFloat(Terrain.rows) * T }

    init(store: GameStore) {
        self.store = store
        super.init(size: CGSize(width: 390, height: 844))
        scaleMode = .resizeFill
        backgroundColor = UIColor(red: 0.80, green: 0.87, blue: 0.95, alpha: 1)
        setup()
    }

    required init?(coder aDecoder: NSCoder) { fatalError() }

    private var sim: ResortSim? { store?.sim }

    // MARK: 좌표

    func toWorld(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x * T, y: (CGFloat(Terrain.rows) - p.y) * T)
    }

    func toGrid(_ w: CGPoint) -> CGPoint {
        CGPoint(x: w.x / T, y: CGFloat(Terrain.rows) - w.y / T)
    }

    // MARK: 준비

    private func setup() {
        addChild(world)
        addChild(cam)
        camera = cam
        terrainNode.anchorPoint = CGPoint(x: 0, y: 0)
        terrainNode.size = CGSize(width: worldW, height: worldH)
        terrainNode.zPosition = 0
        world.addChild(terrainNode)
        let layers: [(SKNode, CGFloat)] = [(slopeLayer, 1), (treeLayer, 3), (buildingLayer, 4), (liftLayer, 5), (chairLayer, 6),
                                           (skierLayer, 7), (glowLayer, 9), (markLayer, 10), (previewLayer, 11)]
        for (n, z) in layers {
            n.zPosition = z
            world.addChild(n)
        }
        night.anchorPoint = CGPoint(x: 0, y: 0)
        night.position = CGPoint(x: -T * 10, y: -T * 10)
        night.size = CGSize(width: worldW + T * 20, height: worldH + T * 20)
        night.zPosition = 8
        night.alpha = 0
        world.addChild(night)
        glowLayer.alpha = 0

        draftNode.lineCap = .round
        draftNode.lineJoin = .round
        draftNode.lineWidth = T * 0.8
        previewLayer.addChild(draftNode)
        draftLabel.fontName = "AppleSDGothicNeo-Bold"
        draftLabel.fontSize = 15
        draftLabel.fontColor = Palette.ink
        draftLabel.zPosition = 1
        previewLayer.addChild(draftLabel)

        selectRing.strokeColor = UIColor.systemYellow
        selectRing.lineWidth = 3
        selectRing.glowWidth = 2
        selectRing.isHidden = true
        selectRing.zPosition = 6
        skierLayer.addChild(selectRing)

        snow.zPosition = 50
        cam.addChild(snow)
    }

    override func didMove(to view: SKView) {
        view.isMultipleTouchEnabled = true
        if pan == nil {
            let p = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            p.maximumNumberOfTouches = 2
            p.delegate = self
            view.addGestureRecognizer(p)
            pan = p
            let z = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            z.delegate = self
            view.addGestureRecognizer(z)
            pinch = z
            let t = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            t.delegate = self
            view.addGestureRecognizer(t)
            tapper = t
        }
    }

    override func willMove(from view: SKView) {
        for g in [pan, pinch, tapper] as [UIGestureRecognizer?] {
            if let g { view.removeGestureRecognizer(g) }
        }
        pan = nil
        pinch = nil
        tapper = nil
    }

    override func didChangeSize(_ oldSize: CGSize) {
        snow.position = CGPoint(x: 0, y: size.height / 2 + 20)
        snow.particlePositionRange = CGVector(dx: size.width * 1.4, dy: 20)
        if size.width > 10 && !placedCamera {
            placedCamera = true
            let s = fitScale
            cam.setScale(s)
            cam.position = CGPoint(x: worldW / 2, y: size.height * s / 2 - T * 12)
        }
        clampCamera()
    }

    private var fitScale: CGFloat { worldW / max(1, size.width) }
    private var minScale: CGFloat { 0.45 }
    private var maxScale: CGFloat { max(fitScale * 1.25, 1) }

    private func clampCamera() {
        let s = cam.xScale
        let halfW = size.width * s / 2, halfH = size.height * s / 2
        // 위쪽 HUD와 아래쪽 도구 막대에 가려지는 만큼 지도 밖까지 움직일 수 있게 한다
        let mx = T * 1.5, top = T * 9, bottom = T * 12
        var p = cam.position
        let loX = halfW - mx, hiX = worldW - halfW + mx
        p.x = loX > hiX ? (loX + hiX) / 2 : min(max(p.x, loX), hiX)
        let loY = halfH - bottom, hiY = worldH - halfH + top
        p.y = loY > hiY ? (loY + hiY) / 2 : min(max(p.y, loY), hiY)
        cam.position = p
    }

    // MARK: 제스처

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        guard let view else { return }
        let tr = g.translation(in: view)
        cam.position = CGPoint(x: cam.position.x - tr.x * cam.xScale, y: cam.position.y + tr.y * cam.yScale)
        g.setTranslation(.zero, in: view)
        clampCamera()
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { pinchStart = cam.xScale }
        let s = min(max(pinchStart / max(0.01, g.scale), minScale), maxScale)
        cam.setScale(s)
        clampCamera()
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let store, let sim, let view else { return }
        let wp = convertPoint(fromView: g.location(in: view))
        let gp = toGrid(wp)
        let tile = Terrain.tile(at: gp)

        if let y = sim.yeti, distance(y.pos, gp) < 1.1 {
            store.photographYeti()
            return
        }
        switch store.tool {
        case .browse:
            if let sk = sim.skier(near: gp) {
                store.selection = .skier(sk.id)
            } else if let b = sim.building(at: tile) {
                store.selection = .building(b.id)
            } else if let l = sim.lift(near: gp) {
                store.selection = .lift(l.id)
            } else if let sl = sim.slope(at: tile) {
                store.selection = .slope(sl.id)
            } else {
                store.selection = nil
            }
        case .slope:
            store.showToast("손가락을 떼지 말고 산 위에서 아래로 쭉 그어 주세요")
        case .lift(let kind):
            guard store.pending == nil, sim.s.terrain.inBounds(tile) else { return }
            if let first = liftFirst {
                liftFirst = nil
                store.proposeLift(kind, first, tile)
            } else {
                if sim.s.terrain.kindAt(tile) == .rock {
                    store.showToast("바위 위에는 정류장을 지을 수 없어요")
                    return
                }
                liftFirst = tile
                store.uiVersion += 1
                store.showToast("좋아요! 이제 반대쪽 정류장 자리를 누르세요")
            }
        case .building(let kind):
            store.placeBuilding(kind, at: tile)
        case .ride:
            if let sl = sim.slope(at: tile) {
                store.startRide(sl.id)
            } else {
                store.showToast("타고 싶은 코스(색칠된 길)를 눌러 주세요")
            }
        case .demolish:
            if let b = sim.building(at: tile) {
                store.proposeDemolish(.building(b.id))
            } else if let l = sim.lift(near: gp) {
                store.proposeDemolish(.lift(l.id))
            } else if let sl = sim.slope(at: tile) {
                store.proposeDemolish(.slope(sl.id))
            } else {
                store.showToast("철거할 코스·리프트·건물을 눌러 주세요")
            }
        }
    }

    // MARK: 코스 그리기 (한 손가락)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let store, let sim, store.tool == .slope, store.pending == nil, let t = touches.first else { return }
        if (event?.allTouches?.count ?? 1) > 1 { cancelDraft(); return }
        let tile = Terrain.tile(at: toGrid(t.location(in: self)))
        guard sim.s.terrain.inBounds(tile) else { return }
        if sim.s.terrain.kindAt(tile) == .rock {
            store.showToast("바위 지대에서는 시작할 수 없어요")
            return
        }
        drawing = true
        draft = [tile]
        redrawDraft()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawing, let t = touches.first else { return }
        if (event?.allTouches?.count ?? 1) > 1 { cancelDraft(); return }
        let tile = Terrain.tile(at: toGrid(t.location(in: self)))
        if tile != draft.last { extendDraft(to: tile) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drawing else { return }
        drawing = false
        let path = draft
        draft = []
        redrawDraft()
        if path.count >= 2 {
            store?.proposeSlope(path)
        } else {
            store?.showToast("산 위에서 아래로 길게 그어 주세요")
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelDraft()
    }

    private func cancelDraft() {
        drawing = false
        draft = []
        redrawDraft()
    }

    private func hint(_ text: String) {
        let now = CACurrentMediaTime()
        if now - lastHint > 1.5 {
            lastHint = now
            store?.showToast(text)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func extendDraft(to target: GridPos) {
        guard let sim else { return }
        var n = 0
        while let last = draft.last, last != target, n < 40 {
            n += 1
            let dc = target.c > last.c ? 1 : (target.c < last.c ? -1 : 0)
            let dr = target.r > last.r ? 1 : (target.r < last.r ? -1 : 0)
            let next = GridPos(last.c + dc, last.r + dr)
            if draft.count >= 2 && next == draft[draft.count - 2] {
                draft.removeLast()
                continue
            }
            if draft.contains(next) { break }
            switch sim.canExtend(from: last, to: next) {
            case .ok:
                draft.append(next)
            case .uphill:
                hint("오르막·평지로는 코스를 그릴 수 없어요")
                n = 99
            case .rock:
                hint("바위 지대는 지날 수 없어요")
                n = 99
            case .outside:
                n = 99
            }
        }
        redrawDraft()
    }

    private func redrawDraft() {
        guard let sim, draft.count >= 1 else {
            draftNode.path = nil
            draftLabel.text = nil
            return
        }
        let path = CGMutablePath()
        path.move(to: toWorld(draft[0].center))
        for p in draft.dropFirst() { path.addLine(to: toWorld(p.center)) }
        if draft.count == 1 { path.addLine(to: toWorld(draft[0].center).applying(CGAffineTransform(translationX: 0.5, y: 0))) }
        draftNode.path = path
        let (d, _) = ResortSim.difficulty(sim.s.terrain, draft)
        draftNode.strokeColor = d.uiColor.withAlphaComponent(0.6)
        draftLabel.text = draft.count >= 2 ? "\(d.symbol) \(d.name) · \(draft.count)칸" : "아래로 그어요 ↓"
        draftLabel.fontColor = d.uiColor
        if let last = draft.last {
            draftLabel.position = toWorld(last.center) + CGPoint(x: 0, y: T * 1.3)
        }
    }

    // MARK: 매 프레임

    override func update(_ currentTime: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 60 : min(0.1, currentTime - lastTime)
        lastTime = currentTime
        guard let store, let sim else { return }
        store.frame(dt)
        guard store.sim != nil else { return }
        if sim.terrainVersion != builtTerrain { rebuildTerrain(sim) }
        if sim.structureVersion != builtStructure { rebuildStructures(sim) }
        if store.uiVersion != builtUI { rebuildMarks(sim, store) }
        updateChairs(sim)
        updateSkiers(sim, store)
        updateYeti(sim)
        updateAtmosphere(sim)
    }

    // MARK: 지형·나무

    private func rebuildTerrain(_ sim: ResortSim) {
        builtTerrain = sim.terrainVersion
        let t = sim.s.terrain
        terrainNode.texture = Art.terrainTexture(t)
        treeLayer.removeAllChildren()
        for r in 0..<Terrain.rows {
            for c in 0..<Terrain.cols {
                let p = GridPos(c, r)
                let kind = t.kindAt(p)
                guard kind == .forest || kind == .rock else { continue }
                var rng = SplitMix(seed: UInt64(c * 7919 + r * 104_729 + 17))
                let count = kind == .forest ? 2 : 1
                for _ in 0..<count {
                    let tex = kind == .forest ? Art.tree : Art.rock
                    let node = SKSpriteNode(texture: tex)
                    let s = CGFloat(0.85 + rng.unit() * 0.35)
                    node.size = kind == .forest ? CGSize(width: T * 0.62 * s, height: T * 0.78 * s) : CGSize(width: T * 0.7 * s, height: T * 0.52 * s)
                    let jx = CGFloat(rng.unit() - 0.5) * 0.6, jy = CGFloat(rng.unit() - 0.5) * 0.6
                    node.position = toWorld(CGPoint(x: CGFloat(c) + 0.5 + jx, y: CGFloat(r) + 0.5 + jy))
                    node.zPosition = (worldH - node.position.y) / worldH * 0.9
                    treeLayer.addChild(node)
                }
            }
        }
    }

    // MARK: 코스·리프트·건물

    private func rebuildStructures(_ sim: ResortSim) {
        builtStructure = sim.structureVersion
        slopeLayer.removeAllChildren()
        buildingLayer.removeAllChildren()
        liftLayer.removeAllChildren()
        chairLayer.removeAllChildren()
        glowLayer.removeAllChildren()
        chairs = [:]
        brokenMarks = [:]

        for sl in sim.s.slopes {
            let path = CGMutablePath()
            path.move(to: toWorld(sl.start.center))
            for p in sl.path.dropFirst() { path.addLine(to: toWorld(p.center)) }
            let wide = SKShapeNode(path: path)
            wide.strokeColor = sl.difficulty.uiColor.withAlphaComponent(0.26)
            wide.lineWidth = T * 0.95
            wide.lineCap = .round
            wide.lineJoin = .round
            slopeLayer.addChild(wide)
            let groom = SKShapeNode(path: path)
            groom.strokeColor = sim.isIcy(sl.id) ? UIColor(red: 0.6, green: 0.9, blue: 1, alpha: 0.75) : UIColor.white.withAlphaComponent(0.45)
            groom.lineWidth = T * 0.5
            groom.lineCap = .round
            groom.lineJoin = .round
            groom.zPosition = 0.1
            slopeLayer.addChild(groom)
            let dash = SKShapeNode(path: path.copy(dashingWithPhase: 0, lengths: [7, 7]))
            dash.strokeColor = sl.difficulty.uiColor.withAlphaComponent(0.85)
            dash.lineWidth = 2
            dash.zPosition = 0.2
            slopeLayer.addChild(dash)

            let sign = SKShapeNode(rectOf: CGSize(width: T * 0.66, height: T * 0.5), cornerRadius: 5)
            sign.fillColor = sl.difficulty.uiColor
            sign.strokeColor = .white
            sign.lineWidth = 1.5
            sign.position = toWorld(sl.start.center) + CGPoint(x: -T * 0.7, y: T * 0.1)
            sign.zPosition = 0.5
            let sym = SKLabelNode(text: sl.difficulty.symbol)
            sym.fontName = "AppleSDGothicNeo-Bold"
            sym.fontSize = sl.difficulty == .black ? 9 : 12
            sym.fontColor = .white
            sym.verticalAlignmentMode = .center
            sign.addChild(sym)
            let name = SKLabelNode(text: sl.name)
            name.fontName = "AppleSDGothicNeo-Bold"
            name.fontSize = 10
            name.fontColor = Palette.ink
            name.verticalAlignmentMode = .top
            name.position = CGPoint(x: 0, y: -T * 0.3)
            sign.addChild(name)
            slopeLayer.addChild(sign)
        }

        for b in sim.s.buildings {
            let node = SKShapeNode(rectOf: CGSize(width: T * 0.86, height: T * 0.86), cornerRadius: 7)
            node.fillColor = .white
            node.strokeColor = b.kind == .snowpark ? UIColor.systemPurple : UIColor(red: 0.85, green: 0.45, blue: 0.15, alpha: 1)
            node.lineWidth = 2
            node.position = toWorld(b.pos.center)
            let label = SKLabelNode(text: b.kind.emoji)
            label.fontSize = T * 0.55
            label.verticalAlignmentMode = .center
            node.addChild(label)
            buildingLayer.addChild(node)
            if b.kind == .lights || b.kind == .lodge || b.kind == .restaurant {
                let glow = SKShapeNode(circleOfRadius: b.kind == .lights ? T * 4.5 : T * 1.6)
                glow.fillColor = UIColor(red: 1, green: 0.85, blue: 0.45, alpha: b.kind == .lights ? 0.28 : 0.35)
                glow.strokeColor = .clear
                glow.blendMode = .add
                glow.position = node.position
                glowLayer.addChild(glow)
            }
            if b.kind == .snowmaker {
                let e = SKEmitterNode()
                e.particleTexture = Art.dot
                e.particleBirthRate = 14
                e.particleLifetime = 1.6
                e.emissionAngle = .pi * 0.75
                e.emissionAngleRange = 0.5
                e.particleSpeed = 40
                e.particleSpeedRange = 15
                e.particleScale = 0.35
                e.particleScaleRange = 0.2
                e.particleAlphaSpeed = -0.6
                e.particleColor = .white
                e.particleColorBlendFactor = 1
                e.yAcceleration = -30
                e.position = CGPoint(x: 0, y: T * 0.3)
                node.addChild(e)
            }
        }

        for l in sim.s.lifts {
            let a = toWorld(l.bottom.center), b = toWorld(l.top.center)
            let col = l.old ? UIColor(red: 0.55, green: 0.36, blue: 0.22, alpha: 1) : l.kind.uiColor
            if l.kind == .carpet {
                let belt = CGMutablePath()
                belt.move(to: a)
                belt.addLine(to: b)
                let n = SKShapeNode(path: belt)
                n.strokeColor = UIColor(red: 0.35, green: 0.38, blue: 0.45, alpha: 0.9)
                n.lineWidth = T * 0.3
                liftLayer.addChild(n)
            } else {
                let d = sim.liftDir(l)
                for off in [0.18, -0.18] {
                    let o = CGPoint(x: -d.dy * off * Double(T), y: -d.dx * off * Double(T))
                    let cable = CGMutablePath()
                    cable.move(to: a + o)
                    cable.addLine(to: b + o)
                    let n = SKShapeNode(path: cable)
                    n.strokeColor = Palette.ink.withAlphaComponent(0.75)
                    n.lineWidth = 1.3
                    liftLayer.addChild(n)
                }
                let towers = max(1, Int(l.length / 3))
                for i in 1..<towers {
                    let p = lerpPoint(a, b, Double(i) / Double(towers))
                    let tower = SKShapeNode(rectOf: CGSize(width: T * 0.18, height: T * 0.18), cornerRadius: 2)
                    tower.fillColor = Palette.ink.withAlphaComponent(0.8)
                    tower.strokeColor = .clear
                    tower.position = p
                    liftLayer.addChild(tower)
                }
                let spacing = max(1.3, l.kind.speed * l.kind.interval)
                let count = max(2, Int(2 * l.length / spacing))
                var list: [SKNode] = []
                for _ in 0..<count {
                    let chair: SKShapeNode
                    if l.kind == .gondola {
                        chair = SKShapeNode(rectOf: CGSize(width: T * 0.36, height: T * 0.36), cornerRadius: 4)
                        chair.fillColor = col
                        chair.strokeColor = .white
                        chair.lineWidth = 1
                    } else {
                        chair = SKShapeNode(rectOf: CGSize(width: T * (l.kind == .chair4 ? 0.42 : 0.3), height: T * 0.14), cornerRadius: 2)
                        chair.fillColor = Palette.ink
                        chair.strokeColor = .clear
                    }
                    chairLayer.addChild(chair)
                    list.append(chair)
                }
                chairs[l.id] = list
            }
            for (p, isTop) in [(a, false), (b, true)] {
                let st = SKShapeNode(rectOf: CGSize(width: T * 0.9, height: T * 0.62), cornerRadius: 4)
                st.fillColor = col
                st.strokeColor = .white
                st.lineWidth = 1.5
                st.position = p
                st.zRotation = CGFloat(atan2(Double(b.y - a.y), Double(b.x - a.x))) - .pi / 2
                st.zPosition = 1
                let lab = SKLabelNode(text: isTop ? "▲" : l.kind.emoji)
                lab.fontSize = isTop ? 10 : T * 0.36
                lab.fontColor = .white
                lab.verticalAlignmentMode = .center
                lab.zRotation = -st.zRotation
                st.addChild(lab)
                liftLayer.addChild(st)
            }
            if l.old {
                let tag = SKLabelNode(text: "낡음")
                tag.fontName = "AppleSDGothicNeo-Bold"
                tag.fontSize = 10
                tag.fontColor = col
                tag.position = a + CGPoint(x: T * 0.75, y: -T * 0.1)
                tag.zPosition = 2
                liftLayer.addChild(tag)
            }
            let broken = SKLabelNode(text: "🔧")
            broken.fontSize = T * 0.6
            broken.position = a + CGPoint(x: 0, y: T * 0.45)
            broken.zPosition = 3
            broken.isHidden = true
            broken.run(.repeatForever(.sequence([.scale(to: 1.25, duration: 0.35), .scale(to: 1, duration: 0.35)])))
            liftLayer.addChild(broken)
            brokenMarks[l.id] = broken
        }
        builtUI = -1
    }

    // MARK: 미리보기·선택 표시

    private func rebuildMarks(_ sim: ResortSim, _ store: GameStore) {
        builtUI = store.uiVersion
        markLayer.removeAllChildren()
        pan?.minimumNumberOfTouches = store.tool == .slope ? 2 : 1
        if case .lift = store.tool {} else { liftFirst = nil }

        // 도구별 안내 표시
        switch store.tool {
        case .slope:
            var spots: [(GridPos, UIColor, String)] = []
            for l in sim.s.lifts { spots.append((l.top, UIColor.systemGreen, "시작")) }
            for l in sim.s.lifts where !sim.s.terrain.nearBase(l.bottom) { spots.append((l.bottom, UIColor.systemBlue, "도착")) }
            for (p, col, text) in spots {
                let ring = SKShapeNode(circleOfRadius: T * 1.6)
                ring.strokeColor = col
                ring.lineWidth = 2
                ring.fillColor = col.withAlphaComponent(0.1)
                ring.position = toWorld(p.center)
                ring.run(.repeatForever(.sequence([.fadeAlpha(to: 0.4, duration: 0.6), .fadeAlpha(to: 1, duration: 0.6)])))
                let lab = SKLabelNode(text: text)
                lab.fontName = "AppleSDGothicNeo-Bold"
                lab.fontSize = 11
                lab.fontColor = col
                lab.position = CGPoint(x: 0, y: T * 1.7)
                ring.addChild(lab)
                markLayer.addChild(ring)
            }
            let baseLine = SKShapeNode(rect: CGRect(x: 0, y: 0, width: worldW, height: CGFloat(Terrain.baseRows + 1) * T))
            baseLine.strokeColor = .clear
            baseLine.fillColor = UIColor.systemBlue.withAlphaComponent(0.08)
            markLayer.addChild(baseLine)
        case .building(let kind):
            for r in 0..<Terrain.rows {
                for c in 0..<Terrain.cols {
                    let p = GridPos(c, r)
                    let ok = sim.buildingProblem(kind, at: p).map { $0 == "돈이 부족해요" } ?? true
                    guard ok else { continue }
                    let sq = SKSpriteNode(color: UIColor.systemGreen.withAlphaComponent(0.22), size: CGSize(width: T - 3, height: T - 3))
                    sq.position = toWorld(p.center)
                    markLayer.addChild(sq)
                }
            }
        case .lift:
            if let f = liftFirst {
                let ring = SKShapeNode(circleOfRadius: T * 0.5)
                ring.strokeColor = .systemOrange
                ring.lineWidth = 3
                ring.position = toWorld(f.center)
                markLayer.addChild(ring)
            }
        default:
            break
        }

        // 확인 대기 중인 건설
        if let p = store.pending {
            switch p {
            case .slope(let path, let q):
                let cg = CGMutablePath()
                cg.move(to: toWorld(path[0].center))
                for g in path.dropFirst() { cg.addLine(to: toWorld(g.center)) }
                let n = SKShapeNode(path: cg)
                n.strokeColor = q.difficulty.uiColor.withAlphaComponent(0.55)
                n.lineWidth = T * 0.9
                n.lineCap = .round
                n.lineJoin = .round
                markLayer.addChild(n)
                let dash = SKShapeNode(path: cg.copy(dashingWithPhase: 0, lengths: [6, 6]))
                dash.strokeColor = .white
                dash.lineWidth = 2
                markLayer.addChild(dash)
            case .lift(let kind, let q):
                let cg = CGMutablePath()
                cg.move(to: toWorld(q.bottom.center))
                cg.addLine(to: toWorld(q.top.center))
                let n = SKShapeNode(path: cg.copy(dashingWithPhase: 0, lengths: [8, 5]))
                n.strokeColor = q.valid ? kind.uiColor : .systemRed
                n.lineWidth = 4
                markLayer.addChild(n)
                for g in [q.bottom, q.top] {
                    let st = SKShapeNode(rectOf: CGSize(width: T * 0.9, height: T * 0.9), cornerRadius: 5)
                    st.strokeColor = q.valid ? kind.uiColor : .systemRed
                    st.lineWidth = 3
                    st.position = toWorld(g.center)
                    markLayer.addChild(st)
                }
            case .demolish(let target, _, _):
                highlight(target: target, sim: sim, color: .systemRed)
            }
        }

        // 선택 표시
        if let sel = store.selection {
            switch sel {
            case .lift(let id): highlight(target: .lift(id), sim: sim, color: .systemYellow)
            case .slope(let id): highlight(target: .slope(id), sim: sim, color: .systemYellow)
            case .building(let id): highlight(target: .building(id), sim: sim, color: .systemYellow)
            case .skier: break
            }
        }
    }

    private func highlight(target: DemolishTarget, sim: ResortSim, color: UIColor) {
        switch target {
        case .lift(let id):
            guard let l = sim.liftById[id] else { return }
            let cg = CGMutablePath()
            cg.move(to: toWorld(l.bottom.center))
            cg.addLine(to: toWorld(l.top.center))
            let n = SKShapeNode(path: cg)
            n.strokeColor = color.withAlphaComponent(0.7)
            n.lineWidth = 8
            n.lineCap = .round
            markLayer.addChild(n)
        case .slope(let id):
            guard let sl = sim.slopeById[id] else { return }
            let cg = CGMutablePath()
            cg.move(to: toWorld(sl.start.center))
            for g in sl.path.dropFirst() { cg.addLine(to: toWorld(g.center)) }
            let n = SKShapeNode(path: cg)
            n.strokeColor = color.withAlphaComponent(0.5)
            n.lineWidth = T * 1.05
            n.lineCap = .round
            n.lineJoin = .round
            markLayer.addChild(n)
        case .building(let id):
            guard let b = sim.s.buildings.first(where: { $0.id == id }) else { return }
            let n = SKShapeNode(rectOf: CGSize(width: T * 1.1, height: T * 1.1), cornerRadius: 8)
            n.strokeColor = color
            n.lineWidth = 3
            n.position = toWorld(b.pos.center)
            markLayer.addChild(n)
        }
    }

    // MARK: 움직이는 것들

    private func updateChairs(_ sim: ResortSim) {
        for l in sim.s.lifts {
            brokenMarks[l.id]?.isHidden = !sim.isBroken(l.id)
            guard let list = chairs[l.id], let rt = sim.liftRT[l.id] else { continue }
            let len = max(1, l.length)
            let loop = 2 * len
            let spacing = loop / Double(list.count)
            let ang = CGFloat(atan2(-Double(l.top.r - l.bottom.r), Double(l.top.c - l.bottom.c)))
            for (k, node) in list.enumerated() {
                var s = (rt.travel + Double(k) * spacing).truncatingRemainder(dividingBy: loop)
                if s < 0 { s += loop }
                let p = s < len ? sim.ridePos(l, t: s / len, down: false) : sim.ridePos(l, t: (s - len) / len, down: true)
                node.position = toWorld(p)
                node.zRotation = ang - .pi / 2
            }
        }
    }

    private func updateSkiers(_ sim: ResortSim, _ store: GameStore) {
        var seen = Set<Int>()
        var selectedNode: SKNode?
        var selectedId: Int?
        if case .skier(let id) = store.selection { selectedId = id }
        for sk in sim.skiers.values {
            if case .gone = sk.phase { continue }
            seen.insert(sk.id)
            let node: SkierNode
            if let n = skierNodes[sk.id] {
                node = n
            } else {
                node = SkierNode(sk)
                skierNodes[sk.id] = node
                skierLayer.addChild(node)
            }
            if case .resting = sk.phase {
                node.isHidden = true
                continue
            }
            node.isHidden = false
            node.position = toWorld(sk.pos)
            let angle = CGFloat(-sk.heading)
            var walking = false
            if case .walking = sk.phase { walking = true }
            node.skis.isHidden = walking
            if sk.fall > 0 {
                node.skis.zRotation = angle + 1.3
                node.body.zRotation += 0.25
            } else {
                node.skis.zRotation = angle - .pi / 2
                node.body.zRotation = 0
            }
            if sk.jump > 0 {
                let p = (0.9 - sk.jump) / 0.9
                node.setScale(1 + 0.75 * CGFloat(sin(p * Double.pi)))
                node.zPosition = 3
            } else {
                if node.xScale != 1 { node.setScale(1) }
                if case .riding = sk.phase { node.zPosition = 2 } else { node.zPosition = 0 }
            }
            if let th = sk.thought, let emoji = th.split(separator: " ").last {
                node.bubble.text = String(emoji)
                node.bubble.isHidden = false
            } else {
                node.bubble.isHidden = true
            }
            if sk.id == selectedId { selectedNode = node }
        }
        for (id, node) in skierNodes where !seen.contains(id) {
            node.removeFromParent()
            skierNodes[id] = nil
        }
        if let n = selectedNode {
            selectRing.isHidden = false
            selectRing.position = n.position
        } else {
            selectRing.isHidden = true
        }
    }

    private func updateYeti(_ sim: ResortSim) {
        guard let y = sim.yeti else {
            if let n = yetiNode {
                n.run(.sequence([.fadeOut(withDuration: 0.4), .removeFromParent()]))
                yetiNode = nil
            }
            return
        }
        if yetiNode == nil {
            let n = SKSpriteNode(texture: Art.yeti)
            n.size = CGSize(width: T * 1.15, height: T * 1.26)
            n.zPosition = 8
            n.alpha = 0
            n.run(.fadeIn(withDuration: 0.6))
            let inner = SKAction.sequence([.moveBy(x: 0, y: 3, duration: 0.25), .moveBy(x: 0, y: -3, duration: 0.25)])
            n.run(.repeatForever(inner), withKey: "bob")
            let ring = SKShapeNode(circleOfRadius: T * 0.9)
            ring.strokeColor = UIColor.white
            ring.lineWidth = 2
            ring.run(.repeatForever(.sequence([.scale(to: 1.4, duration: 0.8), .scale(to: 0.8, duration: 0)])))
            ring.run(.repeatForever(.sequence([.fadeAlpha(to: 0, duration: 0.8), .fadeAlpha(to: 1, duration: 0)])))
            n.addChild(ring)
            world.addChild(n)
            yetiNode = n
        }
        yetiNode?.position = toWorld(y.pos)
    }

    private func updateAtmosphere(_ sim: ResortSim) {
        let f = clamp((sim.clock - 16.3) / 1.5, 0, 1)
        var a = f * 0.55
        switch sim.s.weather {
        case .cloudy: a += 0.06
        case .snowy: a += 0.1
        case .blizzard: a += 0.18
        default: break
        }
        night.alpha = CGFloat(a)
        glowLayer.alpha = CGFloat(f)
        if weatherShown != sim.s.weather {
            weatherShown = sim.s.weather
            switch sim.s.weather {
            case .snowy:
                snow.particleBirthRate = 45
                snow.xAcceleration = -10
            case .powder:
                snow.particleBirthRate = 22
                snow.xAcceleration = -4
            case .blizzard:
                snow.particleBirthRate = 170
                snow.xAcceleration = -140
            default:
                snow.particleBirthRate = 0
            }
        }
    }

    // MARK: 효과

    func puff(at tiles: [GridPos]) {
        for (i, p) in tiles.enumerated() where i % 2 == 0 || tiles.count < 6 {
            let e = Art.burst(color: .white, count: 10, speed: 50, life: 0.6)
            e.particleBlendMode = .alpha
            e.yAcceleration = 0
            e.position = toWorld(p.center)
            e.zPosition = 12
            world.addChild(e)
            e.run(.sequence([.wait(forDuration: 1.2), .removeFromParent()]))
        }
    }

    func fireworks() {
        let colors: [UIColor] = [.systemPink, .systemYellow, .systemTeal, .systemOrange, .systemPurple, .white]
        let w = size.width, h = size.height
        for i in 0..<7 {
            let color = colors[i % colors.count]
            cam.run(.sequence([.wait(forDuration: Double(i) * 0.4), .run { [weak self] in
                guard let self else { return }
                let e = Art.burst(color: color, count: 60, speed: 120, life: 1.4)
                e.position = CGPoint(x: CGFloat.random(in: (-w * 0.4)...(w * 0.4)), y: CGFloat.random(in: (-h * 0.1)...(h * 0.3)))
                e.zPosition = 40
                self.cam.addChild(e)
                e.run(.sequence([.wait(forDuration: 2.5), .removeFromParent()]))
            }]))
        }
    }

    func flash() {
        let f = SKSpriteNode(color: .white, size: CGSize(width: size.width * 3, height: size.height * 3))
        f.zPosition = 60
        f.alpha = 0.9
        cam.addChild(f)
        f.run(.sequence([.fadeOut(withDuration: 0.5), .removeFromParent()]))
    }
}

func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
