import * as THREE from 'three';
import { GRAV, CELL, clamp } from './config.js';

const GEAR_RATIO = [0.36, 0.68, 1.0];
const BLADE_F = 4.2;   // 차체 중심에서 블레이드까지(m)
const TILLER_F = 4.4;  // 차체 중심에서 틸러까지(m, 뒤쪽)
const GAUGE = 3.1, TRACK_W = 1.25, TRACK_L = 5.0;

export function vehicleStats(spec, upg) {
  const u = (k) => (upg && upg[k]) || 0;
  return {
    power: spec.power * 1000 * (1 + 0.12 * u('engine')),
    mass: spec.mass,
    top: spec.top * (1 + 0.1 * u('speed')),
    bladeW: spec.blade + 0.3 * u('blade'),
    tillerW: spec.tiller + 0.3 * u('blade'),
    fuelMax: spec.fuel * (1 + 0.2 * u('tank')),
    eff: 1 - 0.12 * u('eff'),
    tool: u('tool'),
    grip: spec.grip,
    turn: spec.turn,
    winch: spec.winch,
  };
}

function trackTexture() {
  const c = document.createElement('canvas'); c.width = 64; c.height = 64;
  const g = c.getContext('2d');
  g.fillStyle = '#222'; g.fillRect(0, 0, 64, 64);
  g.fillStyle = '#3a3a3a'; for (let i = 0; i < 4; i++) g.fillRect(0, i * 16 + 2, 64, 8);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

export class Snowcat {
  constructor(scene, spec, upg) {
    this.scene = scene;
    this.root = new THREE.Group();
    scene.add(this.root);
    this.x = -45; this.z = 52; this.yaw = 0; this.y = 0;
    this.v = 0; this.vLat = 0; this.yawRate = 0;
    this.pS = 0; this.rS = 0;
    this.up = new THREE.Vector3(0, 1, 0);
    this.fwd3 = new THREE.Vector3(0, 0, -1);
    this.right3 = new THREE.Vector3(1, 0, 0);
    this.gear = 2;
    this.bladeH = 0.0; this.bladeAngle = 0; this.bladeRaised = true;
    this.tillerDown = false;
    this.lights = true; this.winchOn = false; this.winchAnchor = null;
    this.slipping = false; this.groundHit = false; this.cutRate = 0; this.powFrac = 0; this.load = 0;
    this.trackPhaseL = 0; this.trackPhaseR = 0; this.drumRot = 0; this.beaconRot = 0;
    this.sway = { p: 0, pv: 0, r: 0, rv: 0 };
    this.lastA = 0; this.initialized = false; this.tillerActive = false; this.tillerRev = false;
    this.setSpec(spec, upg);
    this.fuel = this.st.fuelMax;
  }

  setSpec(spec, upg) {
    this.spec = spec;
    this.st = vehicleStats(spec, upg);
    if (this.fuel !== undefined) this.fuel = Math.min(this.fuel, this.st.fuelMax);
    this.buildModel();
  }

  // ---------------- 모델 ----------------
  buildModel() {
    if (this.model) { this.root.remove(this.model); this.model.traverse(o => { if (o.geometry) o.geometry.dispose(); }); }
    const st = this.st;
    const body = new THREE.MeshStandardMaterial({ color: this.spec.color, roughness: 0.45, metalness: 0.2 });
    const dark = new THREE.MeshStandardMaterial({ color: 0x232323, roughness: 0.8 });
    const steel = new THREE.MeshStandardMaterial({ color: 0x8a8f96, roughness: 0.4, metalness: 0.6 });
    const white = new THREE.MeshStandardMaterial({ color: 0xf2f2f2, roughness: 0.5 });
    const glass = new THREE.MeshStandardMaterial({ color: 0x1a2a3a, roughness: 0.1, metalness: 0.3, emissive: 0x0a1420, emissiveIntensity: 0.4 });
    this.lightMat = new THREE.MeshStandardMaterial({ color: 0xffffff, emissive: 0xfff6dd, emissiveIntensity: 2 });
    this.beaconMat = new THREE.MeshStandardMaterial({ color: 0xff8a00, emissive: 0xff7a00, emissiveIntensity: 2 });
    const box = (w, h, d, mat, x, y, z, parent) => {
      const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat);
      m.position.set(x, y, z); m.castShadow = true; parent.add(m); return m;
    };
    const model = new THREE.Group();
    this.model = model;
    this.root.add(model);

    // 무한궤도(고정 몸체 + 움직이는 돌기)
    this.cleats = [];
    const cleatGeo = new THREE.BoxGeometry(TRACK_W + 0.04, 0.09, 0.16);
    for (const side of [-1, 1]) {
      const tx = side * GAUGE / 2;
      box(TRACK_W, 0.78, TRACK_L - 0.9, dark, tx, 0.48, 0, model);
      for (const ez of [-1, 1]) {
        const cyl = new THREE.Mesh(new THREE.CylinderGeometry(0.43, 0.43, TRACK_W, 16), dark);
        cyl.rotation.z = Math.PI / 2; cyl.position.set(tx, 0.48, ez * (TRACK_L / 2 - 0.45)); cyl.castShadow = true; model.add(cyl);
      }
      for (let w = 0; w < 4; w++) {
        const hub = new THREE.Mesh(new THREE.CylinderGeometry(0.3, 0.3, 0.08, 12), steel);
        hub.rotation.z = Math.PI / 2; hub.position.set(tx + side * (TRACK_W / 2 + 0.02), 0.45, -1.7 + w * 1.13); model.add(hub);
      }
      const arr = [];
      for (let c = 0; c < 18; c++) { const m = new THREE.Mesh(cleatGeo, steel); model.add(m); arr.push(m); }
      this.cleats.push({ side, tx, arr });
    }

    // 차체(흔들림 적용)
    const bodyG = new THREE.Group(); model.add(bodyG); this.bodyG = bodyG;
    box(3.25, 0.75, 5.5, body, 0, 1.25, 0, bodyG);
    box(2.9, 0.7, 2.0, body, 0, 1.95, -1.65, bodyG);
    box(2.9, 0.75, 1.7, body, 0, 1.95, 2.0, bodyG);
    box(2.34, 1.45, 2.1, body, 0, 2.6, 0.35, bodyG);
    box(2.38, 0.82, 2.14, glass, 0, 2.78, 0.35, bodyG);
    box(2.55, 0.12, 2.35, white, 0, 3.39, 0.35, bodyG);
    box(2.0, 0.16, 0.24, this.lightMat, 0, 3.52, -0.6, bodyG);
    const beacon = new THREE.Mesh(new THREE.CylinderGeometry(0.13, 0.13, 0.24, 12), this.beaconMat);
    beacon.position.set(0.8, 3.58, 1.1); bodyG.add(beacon); this.beacon = beacon;
    const ex = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.07, 1.0, 8), steel);
    ex.position.set(1.05, 2.7, 1.8); bodyG.add(ex);
    box(0.5, 0.2, 0.1, this.lightMat, -0.95, 2.15, -2.66, bodyG);
    box(0.5, 0.2, 0.1, this.lightMat, 0.95, 2.15, -2.66, bodyG);
    // 운전석 내부(1인칭에서 보임)
    const inner = new THREE.Group(); bodyG.add(inner);
    const dash = new THREE.MeshStandardMaterial({ color: 0x2b2f36, roughness: 0.7 });
    const pillar = new THREE.MeshStandardMaterial({ color: 0x1e2226, roughness: 0.6 });
    box(2.1, 0.22, 0.3, dash, 0, 2.2, -0.55, inner);
    for (const px of [-1.13, 1.13]) for (const pz of [-0.68, 1.38]) box(0.05, 1.45, 0.05, pillar, px, 2.75, pz, inner);
    box(2.3, 0.05, 0.05, pillar, 0, 2.06, -0.68, inner);
    box(0.05, 0.3, 0.05, steel, -0.62, 2.35, -0.25, inner);
    box(0.05, 0.3, 0.05, steel, -0.42, 2.35, -0.25, inner);
    this.screen = box(0.28, 0.16, 0.03, new THREE.MeshStandardMaterial({ color: 0x0b1a10, emissive: 0x19ff70, emissiveIntensity: 0.35 }), 0.55, 2.36, -0.66, inner);
    this.screen.rotation.x = -0.4;

    // 블레이드(앞)
    const bladeG = new THREE.Group(); model.add(bladeG); this.bladeG = bladeG;
    const bladeMat = new THREE.MeshStandardMaterial({ color: 0xd8d8d8, roughness: 0.35, metalness: 0.5 });
    const W = st.bladeW;
    const plate = box(W, 1.15, 0.12, bladeMat, 0, 0.62, 0, bladeG); plate.rotation.x = 0.16;
    box(W, 0.1, 0.45, bladeMat, 0, 1.2, 0.14, bladeG);
    box(W, 0.07, 0.16, steel, 0, 0.04, -0.05, bladeG);
    for (const sx of [-1, 1]) { box(0.08, 1.1, 0.8, bladeMat, sx * W / 2, 0.6, -0.25, bladeG); box(0.22, 0.22, 1.5, steel, sx * 1.1, 0.75, 0.85, bladeG); }
    box(0.3, 0.3, 1.4, steel, 0, 0.9, 0.8, bladeG);
    const pile = new THREE.Mesh(new THREE.CylinderGeometry(1, 1, W * 0.96, 14), new THREE.MeshStandardMaterial({ color: 0xf4f7fb, roughness: 0.95, flatShading: true }));
    pile.rotation.z = Math.PI / 2; pile.castShadow = true; bladeG.add(pile); this.pile = pile; pile.visible = false;

    // 틸러(뒤)
    const tillerG = new THREE.Group(); tillerG.position.set(0, 0, 3.1); model.add(tillerG); this.tillerG = tillerG;
    const TW = st.tillerW;
    box(0.24, 0.24, 1.6, steel, -0.9, 0.85, 0.6, tillerG);
    box(0.24, 0.24, 1.6, steel, 0.9, 0.85, 0.6, tillerG);
    const hood = new THREE.Mesh(new THREE.CylinderGeometry(0.55, 0.55, TW, 18, 1, true, 0, Math.PI), new THREE.MeshStandardMaterial({ color: this.spec.color, roughness: 0.5, side: THREE.DoubleSide }));
    hood.rotation.z = Math.PI / 2; hood.position.set(0, 0.45, 1.3); hood.castShadow = true; tillerG.add(hood);
    const drum = new THREE.Mesh(new THREE.CylinderGeometry(0.36, 0.36, TW - 0.1, 12), new THREE.MeshStandardMaterial({ color: 0x555a60, roughness: 0.6, metalness: 0.4, flatShading: true }));
    drum.rotation.z = Math.PI / 2; drum.position.set(0, 0.42, 1.3); tillerG.add(drum); this.drum = drum;
    const comb = box(TW, 0.04, 1.15, new THREE.MeshStandardMaterial({ color: 0xbfc5cc, roughness: 0.6 }), 0, 0.06, 2.2, tillerG);
    comb.rotation.x = -0.06;

    // 조명
    if (!this.lightsObj) {
      const mk = (x) => {
        const s = new THREE.SpotLight(0xfff3dd, 90, 140, 0.55, 0.45, 1.3);
        s.position.set(x, 3.4, -0.6);
        s.target.position.set(x * 2, 0, -30);
        return s;
      };
      this.spotL = mk(-0.8); this.spotR = mk(0.8);
      this.rearSpot = new THREE.SpotLight(0xfff3dd, 45, 50, 0.8, 0.5, 1.3);
      this.rearSpot.position.set(0, 3.4, 1.4); this.rearSpot.target.position.set(0, 0, 14);
      this.beaconLight = new THREE.PointLight(0xff8a00, 6, 25, 1.6);
      this.beaconLight.position.set(0.8, 3.9, 1.1);
      this.lightsObj = [this.spotL, this.spotR, this.rearSpot];
    }
    for (const s of this.lightsObj) { bodyG.add(s); bodyG.add(s.target); }
    bodyG.add(this.beaconLight);
    this.applyLights();
    this.inner = inner;
  }

  applyLights() {
    const on = this.lights;
    for (const s of this.lightsObj) s.visible = on;
    this.lightMat.emissiveIntensity = on ? 2.2 : 0.05;
  }

  // ---------------- 물리 ----------------
  basis() {
    const fx = Math.sin(this.yaw), fz = -Math.cos(this.yaw);
    return { fx, fz, rx: -fz, rz: fx };
  }

  /**
   * 무한궤도 차량 1스텝. env.groundAt(x,z), env.surfaceInfo(x,z) 필요.
   * 정유압 구동: 스로틀을 놓으면 서서히 서고 경사에서도 버팀(접지력 한계 안에서).
   */
  step(dt, inp, env) {
    const st = this.st;
    const { fx, fz, rx, rz } = this.basis();
    const sample = (f, s) => env.groundAt(this.x + fx * f + rx * s, this.z + fz * f + rz * s);
    const hFL = sample(2.4, -1.55), hFR = sample(2.4, 1.55), hML = sample(0, -1.55), hMR = sample(0, 1.55), hRL = sample(-2.4, -1.55), hRR = sample(-2.4, 1.55);
    const front = (hFL + hFR) / 2, rear = (hRL + hRR) / 2;
    const left = (hFL + hML + hRL) / 3, right = (hFR + hMR + hRR) / 3;
    const center = (hFL + hFR + hML + hMR + hRL + hRR) / 6;
    const pS = (front - rear) / 4.8, rS = (right - left) / 3.1;
    if (!this.initialized) { this.pS = pS; this.rS = rS; this.y = center; this.initialized = true; }
    const k = Math.min(1, dt * 14);
    this.pS += (pS - this.pS) * k; this.rS += (rS - this.rS) * k;
    this.y += (center - this.y) * Math.min(1, dt * 22);

    const cosP = 1 / Math.sqrt(1 + this.pS * this.pS), sinP = this.pS * cosP;
    const cosR = 1 / Math.sqrt(1 + this.rS * this.rS), sinR = this.rS * cosR;
    const gAlong = -GRAV * sinP;
    const gLat = -GRAV * sinR;

    const surf = env.surfaceInfo(this.x, this.z);
    let resist = 0.28 + (1 - surf.q) * 0.3 + (surf.offPiste ? 0.35 : 0) + (this.tillerDown ? 0.3 : 0) + Math.min(1.2, this.cutRate * 0.08) + Math.min(2.5, this.load * CELL * CELL * 0.22);
    let grip = st.grip * (0.86 + 0.14 * surf.q) - (surf.hard > 1.3 ? 0.04 : 0);
    this.winchActive = !!(this.winchOn && this.winchAnchor);
    const T = grip * GRAV * cosP + (this.winchActive ? 4.2 : 0);

    const gearMax = st.top / 3.6 * GEAR_RATIO[this.gear - 1];
    let thr = inp.thr !== undefined ? inp.thr : (inp.fwd ? 1 : 0) - (inp.back ? 1 : 0);
    if (this.fuel <= 0) thr = 0;
    const vT = thr > 0 ? gearMax * thr : thr < 0 ? gearMax * 0.6 * thr : 0;
    let aCmd = clamp((vT - this.v) * 1.8, -3, 2.6);
    if (inp.brake) aCmd = clamp(-this.v / dt, -6, 6);
    const sgn = Math.abs(this.v) > 0.05 ? Math.sign(this.v) : 0;
    let aDrive = aCmd - gAlong + resist * sgn;
    const pm = st.power / st.mass;
    const absv = Math.max(1.2, Math.abs(this.v));
    if (aDrive * (this.v || aDrive) > 0) aDrive = clamp(aDrive, -pm / absv, pm / absv);
    this.slipping = false;
    if (Math.abs(aDrive) > T) { aDrive = Math.sign(aDrive) * T; this.slipping = true; }
    const a = aDrive + gAlong - resist * sgn;
    const vOld = this.v;
    this.v += a * dt;
    if (vT === 0 && !this.slipping && Math.abs(this.v) < 0.06) this.v = 0;
    if (sgn !== 0 && Math.sign(this.v) !== sgn && vT === 0 && !this.slipping) this.v = 0;
    this.lastA = (this.v - vOld) / dt;

    // 조향(좌우 궤도 속도차). 정지 상태에서도 제자리 회전 가능
    const steer = inp.steer !== undefined ? inp.steer : (inp.right ? 1 : 0) - (inp.left ? 1 : 0);
    let turnMax = st.turn * 0.8 * (1 - 0.3 * Math.min(1, Math.abs(this.v) / 7));
    if (this.fuel <= 0) turnMax = 0;
    if (this.slipping) turnMax *= 0.5;
    this.yawRate += (steer * turnMax - this.yawRate) * Math.min(1, dt * 6);
    this.yaw += this.yawRate * dt;

    // 옆 경사 미끄러짐
    const Tlat = grip * GRAV * 1.25 * cosR + (this.winchActive ? 3 : 0);
    let aLat = 0;
    if (Math.abs(gLat) > Tlat) aLat = gLat - Math.sign(gLat) * Tlat;
    this.vLat += aLat * dt;
    this.vLat *= Math.exp(-dt * (aLat ? 0.5 : 4));
    if (aLat) this.slipping = true;

    this.x += (fx * this.v * cosP + rx * this.vLat) * dt;
    this.z += (fz * this.v * cosP + rz * this.vLat) * dt;

    // 연료
    const powerUse = Math.abs(aDrive * this.v) / pm;
    this.powFrac += (clamp(powerUse, 0, 1) - this.powFrac) * Math.min(1, dt * 4);
    const burn = (0.035 + 0.28 * this.powFrac + (this.tillerDown && this.v > 0.3 ? 0.07 : 0) + Math.min(0.1, this.cutRate * 0.02)) * st.eff;
    if (this.fuel > 0) this.fuel = Math.max(0, this.fuel - burn * dt);

    // 3D 자세
    const gx = fx * this.pS + rx * this.rS, gz = fz * this.pS + rz * this.rS;
    this.up.set(-gx, 1, -gz).normalize();
    this.fwd3.set(fx, 0, fz);
    this.fwd3.addScaledVector(this.up, -this.fwd3.dot(this.up)).normalize();
    this.right3.crossVectors(this.fwd3, this.up).normalize();

    this.trackPhaseL += (this.v + this.yawRate * GAUGE / 2) * dt;
    this.trackPhaseR += (this.v - this.yawRate * GAUGE / 2) * dt;
  }

  worldY(s, yl, f) {
    return this.y + this.right3.y * s + this.up.y * yl + this.fwd3.y * f;
  }

  /** 블레이드·궤도·틸러를 눈 격자에 적용 */
  applyTools(dt, env) {
    const st = this.st;
    const { fx, fz, rx, rz } = this.basis();
    const dist = Math.abs(this.v) * dt;
    let cut = 0; this.groundHit = false;
    if (!this.bladeRaised) {
      const bx = this.x + fx * BLADE_F, bz = this.z + fz * BLADE_F;
      const grid = env.gridAt(bx, bz);
      if (grid) {
        const W = st.bladeW;
        const yL = this.worldY(-W / 2, this.bladeH, BLADE_F), yR = this.worldY(W / 2, this.bladeH, BLADE_F);
        const res = grid.applyBlade({ cx: bx, cz: bz, fx, fz, W, angle: this.bladeAngle, yL, yR, dt, hard: grid.slope.hard, load: this.load });
        cut = res.cut; this.groundHit = res.ground; this.load = res.load;
      }
    }
    if ((this.bladeRaised || !env.gridAt(this.x + fx * BLADE_F, this.z + fz * BLADE_F)) && this.load > 0.01) this.dropLoad(env);
    const rate = cut * CELL * CELL / Math.max(dt, 1e-3);
    this.cutRate += (rate - this.cutRate) * Math.min(1, dt * 5);
    if (dist > 0.0005) {
      const g = env.gridAt(this.x, this.z);
      if (g) g.applyTracks({ cx: this.x, cz: this.z, fx, fz, gauge: GAUGE, tw: TRACK_W, len: TRACK_L, dist });
    }
    this.tillerActive = false; this.tillerRev = false;
    if (this.tillerDown) {
      if (this.v > 0.25) {
        const tx = this.x - fx * TILLER_F, tz = this.z - fz * TILLER_F;
        const g = env.gridAt(tx, tz);
        if (g) {
          const kmh = this.v * 3.6, vOpt = 16 + 2 * st.tool;
          const speedQ = kmh > vOpt ? clamp(1 - (kmh - vOpt) / 8, 0.3, 1) : 1;
          const qual = Math.min(1, speedQ * (0.9 + 0.035 * st.tool));
          g.applyTiller({ cx: tx, cz: tz, fx, fz, W: st.tillerW, dist, qual, smoothK: 2.0 * (1 + 0.15 * st.tool) });
          this.tillerActive = true;
        }
      } else if (this.v < -0.3) this.tillerRev = true;
    }
    return cut;
  }

  /** 실은 눈을 날 앞에 내려놓기(블레이드를 들거나 정설 구역을 벗어날 때) */
  dropLoad(env) {
    const { fx, fz } = this.basis();
    const bx = this.x + fx * BLADE_F, bz = this.z + fz * BLADE_F;
    const g = env.gridAt(bx, bz) || env.gridAt(this.x, this.z);
    if (g) g.dropLoad(bx, bz, fx, fz, this.st.bladeW, this.load);
    this.load = 0;
  }

  get loadM3() { return this.load * CELL * CELL; }

  // ---------------- 화면 ----------------
  updateVisual(dt, nightK) {
    const m = new THREE.Matrix4().makeBasis(this.right3, this.up, this.fwd3.clone().negate());
    this.root.quaternion.setFromRotationMatrix(m);
    this.root.position.set(this.x, this.y, this.z);
    // 흔들림(스프링-감쇠)
    const sw = this.sway;
    const tp = clamp(this.lastA * 0.012, -0.05, 0.05), tr = clamp(this.yawRate * this.v * 0.012, -0.05, 0.05);
    sw.pv += ((tp - sw.p) * 60 - sw.pv * 7) * dt; sw.p += sw.pv * dt;
    sw.rv += ((tr - sw.r) * 60 - sw.rv * 7) * dt; sw.r += sw.rv * dt;
    const rumble = (Math.abs(this.v) > 0.3 ? 0.004 : 0.0015) * Math.sin(performance.now() * 0.05);
    this.bodyG.rotation.set(sw.p + rumble, 0, sw.r);
    // 블레이드
    const raised = this.bladeRaised ? 0.95 : 0;
    this.bladeG.position.set(0, this.bladeH + raised, -BLADE_F);
    this.bladeG.rotation.set(0, -Math.atan(0.35 * this.bladeAngle), 0);
    const vol = this.load * CELL * CELL;
    const pr = Math.min(0.85, Math.sqrt(vol / (this.st.bladeW * Math.PI * 0.5 + 1e-6)));
    this.pile.visible = pr > 0.05 && !this.bladeRaised;
    if (this.pile.visible) { this.pile.scale.set(pr, 1, pr * 1.15); this.pile.position.set(0, pr * 0.75, -0.25 - pr * 0.6); }
    // 틸러
    this.tillerG.rotation.x += ((this.tillerDown ? 0 : -0.32) - this.tillerG.rotation.x) * Math.min(1, dt * 4);
    if (this.tillerDown) this.drumRot += dt * 18;
    this.drum.rotation.x = this.drumRot;
    // 궤도 돌기
    const straight = TRACK_L - 0.9, R = 0.43, loop = 2 * straight + 2 * Math.PI * R;
    for (const tr2 of this.cleats) {
      const ph = tr2.side < 0 ? this.trackPhaseL : this.trackPhaseR;
      for (let c = 0; c < tr2.arr.length; c++) {
        let u = ((c / tr2.arr.length) * loop - ph) % loop; if (u < 0) u += loop;
        const mesh = tr2.arr[c];
        let y, z, rot;
        if (u < straight) { z = -straight / 2 + u; y = 0.48 + R; rot = 0; }
        else if (u < straight + Math.PI * R) { const a = (u - straight) / R; z = straight / 2 + Math.sin(a) * R; y = 0.48 + Math.cos(a) * R; rot = -a; }
        else if (u < 2 * straight + Math.PI * R) { z = straight / 2 - (u - straight - Math.PI * R); y = 0.48 - R; rot = Math.PI; }
        else { const a = (u - 2 * straight - Math.PI * R) / R; z = -straight / 2 - Math.sin(a) * R; y = 0.48 - Math.cos(a) * R; rot = Math.PI - a; }
        mesh.position.set(tr2.tx, y, z); mesh.rotation.x = rot;
      }
    }
    this.beaconRot += dt * 9;
    this.beaconLight.position.set(0.8 + Math.cos(this.beaconRot) * 0.6, 3.9, 1.1 + Math.sin(this.beaconRot) * 0.6);
    this.beaconLight.intensity = 3 + 5 * nightK;
    this.beaconMat.emissiveIntensity = 1.2 + Math.max(0, Math.sin(this.beaconRot * 2)) * 2;
    for (const s of this.lightsObj) s.intensity = (s === this.rearSpot ? 45 : 90) * (0.25 + 0.75 * nightK);
  }

  cabCamera(cam, yawOff, pitchOff) {
    const p = new THREE.Vector3(-0.45, 3.05, 0.25);
    this.bodyG.localToWorld(p);
    cam.position.copy(p);
    const dir = this.fwd3.clone().applyAxisAngle(this.up, -yawOff);
    const side = new THREE.Vector3().crossVectors(dir, this.up).normalize();
    dir.applyAxisAngle(side, pitchOff - 0.08);
    cam.up.copy(this.up);
    cam.lookAt(p.clone().add(dir));
  }

  get kmh() { return this.v * 3.6; }
}
