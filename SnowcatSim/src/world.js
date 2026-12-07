import * as THREE from 'three';
import { mergeGeometries } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { SLOPES, MAP, OFF_DEPTH, pisteCenter, smooth, clamp } from './config.js';
import { baseHeight } from './terrain.js';
import { rng, vnoise } from './noise.js';

export const GARAGE = { x: -10, t: -52, pad: { x0: -25, x1: 5, t0: -64, t1: -38 } };
export const MID_FUEL = { x: -30, t: 300 };
export const LIFTS = [
  { name: '은빛 리프트', x: -147, ta: 12, tb: 292, kind: 'chair', h: 9 },
  { name: '설봉 곤돌라', x: -42, ta: 0, tb: 470, kind: 'gondola', h: 13 },
  { name: '독수리 리프트', x: 61, ta: 12, tb: 305, kind: 'chair', h: 9 },
];

const gh = (x, t) => baseHeight(x, -t) + OFF_DEPTH;

function colored(geo, hex) {
  const c = new THREE.Color(hex); const n = geo.attributes.position.count;
  const arr = new Float32Array(n * 3);
  for (let i = 0; i < n; i++) { arr[i * 3] = c.r; arr[i * 3 + 1] = c.g; arr[i * 3 + 2] = c.b; }
  geo.setAttribute('color', new THREE.BufferAttribute(arr, 3));
  return geo;
}
function prism(w, d, h) {
  const s = new THREE.Shape(); s.moveTo(-d / 2, 0); s.lineTo(d / 2, 0); s.lineTo(0, h); s.lineTo(-d / 2, 0);
  const g = new THREE.ExtrudeGeometry(s, { depth: w, bevelEnabled: false });
  g.rotateY(Math.PI / 2); g.translate(-w / 2, 0, 0);
  return g;
}
function textSprite(text, bg, fg, w = 512, h = 128, font = 64) {
  const c = document.createElement('canvas'); c.width = w; c.height = h;
  const g = c.getContext('2d');
  g.fillStyle = bg; g.fillRect(0, 0, w, h);
  g.strokeStyle = 'rgba(255,255,255,0.6)'; g.lineWidth = 6; g.strokeRect(3, 3, w - 6, h - 6);
  g.fillStyle = fg; g.font = `bold ${font}px sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle';
  g.fillText(text, w / 2, h / 2 + 4);
  const t = new THREE.CanvasTexture(c); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
  return t;
}

export class World {
  constructor(scene) {
    this.scene = scene;
    this.circles = [];         // {x, z, r, kind}
    this.boxes = [];           // {x0,x1,z0,z1}
    this.hash = new Map();
    this.lampPos = [];         // {x,y,z, slope:boolean}
    this.lampHeads = [];
    this.r = rng(4242);
    this.buildLights();
    this.buildSky();
    this.buildTrees();
    this.buildLifts();
    this.buildBase();
    this.buildPisteDecor();
    this.buildMidFuel();
    this.indexCircles();
  }

  // ---------- 조명·하늘 ----------
  buildLights() {
    const s = this.scene;
    this.hemi = new THREE.HemisphereLight(0xcfe3ff, 0x8a8f99, 1.0); s.add(this.hemi);
    this.sun = new THREE.DirectionalLight(0xffffff, 2.0);
    this.sun.castShadow = true;
    this.sun.shadow.mapSize.set(2048, 2048);
    const sc = this.sun.shadow.camera; sc.left = -70; sc.right = 70; sc.top = 70; sc.bottom = -70; sc.near = 1; sc.far = 600;
    this.sun.shadow.bias = -0.0005; this.sun.shadow.normalBias = 0.05;
    s.add(this.sun); s.add(this.sun.target);
    this.pool = [];
    for (let i = 0; i < 6; i++) { const p = new THREE.PointLight(0xffe2b0, 0, 55, 1.4); s.add(p); this.pool.push(p); }
  }

  buildSky() {
    const s = this.scene;
    this.skyColor = new THREE.Color(0x9ec4ea);
    s.background = this.skyColor;
    s.fog = new THREE.FogExp2(0x9ec4ea, 0.0015);
    // 별
    const n = 1500, pos = new Float32Array(n * 3), r = this.r;
    for (let i = 0; i < n; i++) {
      const th = r() * Math.PI * 2, ph = Math.acos(r() * 0.95);
      pos[i * 3] = Math.sin(ph) * Math.cos(th) * 1800; pos[i * 3 + 1] = Math.cos(ph) * 1800; pos[i * 3 + 2] = Math.sin(ph) * Math.sin(th) * 1800;
    }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
    this.starMat = new THREE.PointsMaterial({ color: 0xffffff, size: 2.2, sizeAttenuation: false, transparent: true, opacity: 0, fog: false, depthWrite: false });
    this.stars = new THREE.Points(g, this.starMat); this.stars.frustumCulled = false; s.add(this.stars);
    // 달
    const mc = document.createElement('canvas'); mc.width = mc.height = 128;
    const mg = mc.getContext('2d'); const gr = mg.createRadialGradient(64, 64, 10, 64, 64, 64);
    gr.addColorStop(0, 'rgba(255,255,240,1)'); gr.addColorStop(0.35, 'rgba(240,240,255,0.9)'); gr.addColorStop(1, 'rgba(200,210,255,0)');
    mg.fillStyle = gr; mg.fillRect(0, 0, 128, 128);
    this.moon = new THREE.Sprite(new THREE.SpriteMaterial({ map: new THREE.CanvasTexture(mc), fog: false, transparent: true, depthWrite: false }));
    this.moon.scale.set(120, 120, 1); s.add(this.moon);
    // 먼 산맥
    const peaks = []; const rr = rng(77);
    for (let i = 0; i < 46; i++) {
      const a = (i / 46) * Math.PI * 2 + rr() * 0.1, d = 1500 + rr() * 500, h = 150 + rr() * 220;
      const cone = new THREE.ConeGeometry(220 + rr() * 220, h, 5 + Math.floor(rr() * 3));
      cone.translate(Math.cos(a) * d - 40, h / 2 - 60, Math.sin(a) * d - 200);
      peaks.push(cone);
    }
    this.mtnMat = new THREE.MeshBasicMaterial({ color: 0xb8c8dc, fog: false });
    this.mountains = new THREE.Mesh(mergeGeometries(peaks), this.mtnMat);
    s.add(this.mountains);
  }

  /** 시각·날씨에 따라 하늘/빛 갱신. 반환: 밤 정도(0~1) */
  updateSky(min, wx, camPos, focus, lightsFacility) {
    const tod = ((min % 1440) + 1440) % 1440;
    const e = Math.sin(Math.PI * (tod - 390) / (1050 - 390)); // 06:30 일출 ~ 17:30 일몰 (05시부터 여명)
    const day = smooth(-0.12, 0.25, e);
    const tw = Math.max(0, 1 - Math.abs(e) / 0.25) * (e > -0.3 ? 1 : 0);
    const night = 1 - day;
    const cloud = wx.cloud;
    const nightC = new THREE.Color(0x070b18), dayC = new THREE.Color(0x8fbbe6), twC = new THREE.Color(0xe39a6e), grey = new THREE.Color(0x9aa3ad);
    const c = nightC.clone().lerp(dayC, day);
    c.lerp(twC, tw * 0.45 * (1 - cloud));
    const greyAt = grey.clone().multiplyScalar(0.12 + 0.88 * day);
    c.lerp(greyAt, cloud * 0.75);
    this.skyColor.copy(c);
    this.scene.fog.color.copy(c);
    this.scene.fog.density = wx.fog;
    this.mtnMat.color.copy(new THREE.Color(0xdfe8f4).multiplyScalar(0.12 + 0.88 * day)).lerp(c, 0.45 + cloud * 0.4);
    this.mountains.visible = wx.fog < 0.012;
    this.starMat.opacity = night * (1 - cloud) * 0.9;
    // 태양/달
    const az = (tod / 1440) * Math.PI * 2;
    const sunDir = new THREE.Vector3(Math.cos(az) * 0.6, Math.max(0.15, Math.abs(e)) , Math.sin(az) * 0.6 - 0.5).normalize();
    const isSun = e > 0;
    this.sun.color.set(isSun ? (e < 0.3 ? 0xffc89a : 0xfff6ea) : 0x9fb4ff);
    this.sun.intensity = isSun ? (0.4 + 2.2 * smooth(0, 0.5, e)) * (1 - cloud * 0.6) : 0.22 * (1 - cloud * 0.8);
    this.hemi.intensity = 0.12 + 1.0 * day * (1 - cloud * 0.25) + (lightsFacility ? 0.12 * night : 0);
    this.hemi.color.set(isSun ? 0xd6e6ff : 0x6f84c4);
    const fp = focus;
    this.sun.position.set(fp.x + sunDir.x * 300, fp.y + sunDir.y * 300, fp.z + sunDir.z * 300);
    this.sun.target.position.copy(fp);
    this.moon.position.set(camPos.x - 900, camPos.y + 700, camPos.z - 1200);
    this.moon.visible = !isSun && cloud < 0.7;
    this.stars.position.copy(camPos);
    this.mountains.position.set(camPos.x * 0.9, camPos.y * 0.3, camPos.z * 0.9);
    return night;
  }

  // ---------- 숲 ----------
  buildTrees() {
    const parts = [
      colored(new THREE.CylinderGeometry(0.18, 0.28, 1.6, 6).translate(0, 0.8, 0), 0x4a3424),
      colored(new THREE.ConeGeometry(1.9, 3.4, 7).translate(0, 2.9, 0), 0x1f4a33),
      colored(new THREE.ConeGeometry(1.4, 2.8, 7).translate(0, 4.5, 0), 0x245a3c),
      colored(new THREE.ConeGeometry(0.85, 1.9, 7).translate(0, 5.9, 0), 0x2a6644),
      colored(new THREE.ConeGeometry(1.5, 0.5, 7).translate(0, 4.1, 0), 0xe9f0f6),
      colored(new THREE.ConeGeometry(0.9, 0.55, 7).translate(0, 5.5, 0), 0xf2f6fa),
    ];
    const geo = mergeGeometries(parts);
    const mat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.9, flatShading: true });
    const pts = [];
    const r = this.r;
    const nearLift = (x, t) => LIFTS.some(l => Math.abs(x - l.x) < 7 && t > l.ta - 12 && t < l.tb + 12);
    for (let t = MAP.t0 + 4; t < MAP.t1 - 4; t += 6.5) for (let x = MAP.x0 + 4; x < MAP.x1 - 4; x += 6.5) {
      const px = x + (r() - 0.5) * 5, pt = t + (r() - 0.5) * 5;
      if (SLOPES.some(s => px > s.dom.x0 - 2 && px < s.dom.x1 + 2 && pt > s.dom.t0 - 2 && pt < s.dom.t1 + 2)) continue;
      if (pt < 40 && px > -275 && px < 195) continue;
      if (nearLift(px, pt)) continue;
      if (Math.hypot(px - MID_FUEL.x, pt - MID_FUEL.t) < 20) continue;
      let p = 0.55 + 0.35 * vnoise(px / 30, pt / 30);
      if (pt > 440) p *= 0.45;
      if (r() > p) continue;
      pts.push([px, pt, 0.75 + r() * 0.7]);
    }
    const inst = new THREE.InstancedMesh(geo, mat, pts.length);
    const m = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), p = new THREE.Vector3();
    const yAxis = new THREE.Vector3(0, 1, 0);
    pts.forEach((pp, i) => {
      q.setFromAxisAngle(yAxis, r() * 6.28);
      sc.set(pp[2], pp[2] * (0.9 + r() * 0.3), pp[2]);
      p.set(pp[0], gh(pp[0], pp[1]) - 0.3, -pp[1]);
      m.compose(p, q, sc); inst.setMatrixAt(i, m);
      this.circles.push({ x: pp[0], z: -pp[1], r: 0.9 * pp[2], kind: 'tree' });
    });
    inst.castShadow = true; inst.receiveShadow = false;
    this.scene.add(inst);
    this.treeCount = pts.length;
    // 바위
    const rockGeo = new THREE.DodecahedronGeometry(1.6, 0);
    const rockMat = new THREE.MeshStandardMaterial({ color: 0x6b6f76, roughness: 1, flatShading: true });
    const rocks = [];
    for (let i = 0; i < 160; i++) {
      const x = MAP.x0 + r() * (MAP.x1 - MAP.x0), t = 60 + r() * 440;
      if (SLOPES.some(s => x > s.dom.x0 - 3 && x < s.dom.x1 + 3 && t > s.dom.t0 - 3 && t < s.dom.t1 + 3)) continue;
      if (nearLift(x, t) || Math.hypot(x - MID_FUEL.x, t - MID_FUEL.t) < 20) continue;
      rocks.push([x, t, 0.5 + r() * 1.4]);
    }
    const ri = new THREE.InstancedMesh(rockGeo, rockMat, rocks.length);
    rocks.forEach((rk, i) => {
      q.setFromEuler(new THREE.Euler(r() * 3, r() * 3, r() * 3)); sc.set(rk[2], rk[2] * 0.7, rk[2]);
      p.set(rk[0], gh(rk[0], rk[1]) - 0.2, -rk[1]); m.compose(p, q, sc); ri.setMatrixAt(i, m);
      this.circles.push({ x: rk[0], z: -rk[1], r: 1.3 * rk[2], kind: 'rock' });
    });
    ri.castShadow = true; this.scene.add(ri);
  }

  // ---------- 리프트·곤돌라 ----------
  buildLifts() {
    this.lifts = [];
    const towerMat = new THREE.MeshStandardMaterial({ color: 0x5c6670, roughness: 0.5, metalness: 0.6 });
    const cableMat = new THREE.LineBasicMaterial({ color: 0x222222 });
    const stationMat = new THREE.MeshStandardMaterial({ color: 0x7a3b2e, roughness: 0.7 });
    const roofMat = new THREE.MeshStandardMaterial({ color: 0x33373d, roughness: 0.6 });
    for (const L of LIFTS) {
      const n = Math.max(2, Math.round((L.tb - L.ta) / 42));
      const tops = [];
      for (let i = 0; i <= n; i++) {
        const t = L.ta + (L.tb - L.ta) * i / n, g = gh(L.x, t);
        const h = (i === 0 || i === n) ? 6 : L.h;
        tops.push(new THREE.Vector3(L.x, g + h, -t));
        if (i !== 0 && i !== n) {
          const tw = new THREE.Mesh(new THREE.CylinderGeometry(0.3, 0.45, h, 8), towerMat);
          tw.position.set(L.x, g + h / 2, -t); tw.castShadow = true; this.scene.add(tw);
          const bar = new THREE.Mesh(new THREE.BoxGeometry(6, 0.35, 0.35), towerMat);
          bar.position.set(L.x, g + h, -t); this.scene.add(bar);
          this.circles.push({ x: L.x, z: -t, r: 0.8, kind: 'tower' });
        }
      }
      for (const end of [0, n]) {
        const tt = L.ta + (L.tb - L.ta) * end / n, g = gh(L.x, tt);
        const st = new THREE.Mesh(new THREE.BoxGeometry(9, 6, 11), stationMat); st.position.set(L.x, g + 3, -tt); st.castShadow = true; this.scene.add(st);
        const rf = new THREE.Mesh(prism(12, 10, 3), roofMat); rf.rotation.y = Math.PI / 2; rf.position.set(L.x, g + 6, -tt); this.scene.add(rf);
        this.boxes.push({ x0: L.x - 4.5, x1: L.x + 4.5, z0: -tt - 5.5, z1: -tt + 5.5 });
      }
      const lines = [];
      for (const off of [-2.5, 2.5]) {
        const pts = tops.map(p => new THREE.Vector3(p.x + off, p.y, p.z));
        lines.push(pts);
        const g = new THREE.BufferGeometry().setFromPoints(pts);
        this.scene.add(new THREE.Line(g, cableMat));
      }
      // 의자/캐빈
      let carrierGeo;
      if (L.kind === 'gondola') {
        carrierGeo = mergeGeometries([
          colored(new THREE.BoxGeometry(0.12, 2.2, 0.12).translate(0, -1.1, 0), 0x333333),
          colored(new THREE.BoxGeometry(2.0, 2.1, 2.0).translate(0, -3.2, 0), 0xc8302a),
          colored(new THREE.BoxGeometry(2.05, 0.8, 2.05).translate(0, -2.9, 0), 0x22303d),
        ]);
      } else {
        carrierGeo = mergeGeometries([
          colored(new THREE.BoxGeometry(0.1, 2.0, 0.1).translate(0, -1.0, 0), 0x333333),
          colored(new THREE.BoxGeometry(2.4, 0.15, 0.7).translate(0, -2.0, 0.1), 0x2f5d9b),
          colored(new THREE.BoxGeometry(2.4, 0.8, 0.12).translate(0, -1.6, 0.42), 0x2f5d9b),
        ]);
      }
      const spacing = L.kind === 'gondola' ? 34 : 15;
      const seg = (pts) => { const ls = [0]; for (let i = 1; i < pts.length; i++) ls.push(ls[i - 1] + pts[i].distanceTo(pts[i - 1])); return ls; };
      const upL = seg(lines[1]), dnL = seg(lines[0]);
      const len = upL[upL.length - 1];
      const count = Math.floor(2 * len / spacing);
      const inst = new THREE.InstancedMesh(carrierGeo, new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.6 }), count);
      inst.castShadow = true; inst.frustumCulled = false;
      this.scene.add(inst);
      this.lifts.push({ L, inst, up: lines[1], dn: lines[0], upL, dnL, len, count, spacing, phase: 0 });
    }
    this.updateLifts(0, true);
  }

  updateLifts(dt, running) {
    const m = new THREE.Matrix4(), p = new THREE.Vector3(), q = new THREE.Quaternion(), s = new THREE.Vector3(1, 1, 1);
    const at = (pts, ls, d) => {
      let i = 1; while (i < ls.length - 1 && ls[i] < d) i++;
      const a = pts[i - 1], b = pts[i], f = (d - ls[i - 1]) / (ls[i] - ls[i - 1]);
      return p.copy(a).lerp(b, clamp(f, 0, 1));
    };
    for (const lf of this.lifts) {
      if (running) lf.phase += dt * (lf.L.kind === 'gondola' ? 5 : 2.3);
      for (let c = 0; c < lf.count; c++) {
        let u = (c * lf.spacing + lf.phase) % (2 * lf.len);
        if (u < lf.len) { at(lf.up, lf.upL, u); q.identity(); }
        else { at(lf.dn, lf.dnL, 2 * lf.len - u); q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), Math.PI); }
        m.compose(p, q, s); lf.inst.setMatrixAt(c, m);
      }
      lf.inst.instanceMatrix.needsUpdate = true;
    }
  }

  // ---------- 베이스(정비고·로지·주차장) ----------
  buildBase() {
    const s = this.scene;
    const add = (geo, mat, x, y, z, ry = 0) => { const m = new THREE.Mesh(geo, mat); m.position.set(x, y, z); m.rotation.y = ry; m.castShadow = true; m.receiveShadow = true; s.add(m); return m; };
    const wall = new THREE.MeshStandardMaterial({ color: 0xb9b2a6, roughness: 0.8 });
    const steelWall = new THREE.MeshStandardMaterial({ color: 0x8d99a6, roughness: 0.6, metalness: 0.3 });
    const roof = new THREE.MeshStandardMaterial({ color: 0x3c4148, roughness: 0.6 });
    const wood = new THREE.MeshStandardMaterial({ color: 0x8a5a36, roughness: 0.8 });
    // 정비고
    const gx = GARAGE.x, gt = -75, gy = gh(gx, gt);
    add(new THREE.BoxGeometry(30, 11, 18), steelWall, gx, gy + 5.5, -gt);
    add(prism(30, 19, 3.5), roof, gx, gy + 11, -gt);
    for (const dx of [-7.5, 7.5]) {
      add(new THREE.BoxGeometry(9, 7.5, 0.3), new THREE.MeshStandardMaterial({ color: 0x2b2f35, roughness: 0.5 }), gx + dx, gy + 3.75, -gt - 9.05);
    }
    const sign = new THREE.Mesh(new THREE.PlaneGeometry(12, 2.4), new THREE.MeshBasicMaterial({ map: textSprite('정비고 · 급유', '#e2502a', '#fff') }));
    sign.position.set(gx, gy + 9.3, -gt - 9.25); sign.rotation.y = Math.PI; s.add(sign);
    this.boxes.push({ x0: gx - 15, x1: gx + 15, z0: -gt - 9, z1: -gt + 9 });
    // 작업장 바닥 표시
    const pad = GARAGE.pad;
    const lineMat = new THREE.MeshBasicMaterial({ color: 0xffd400 });
    const py = gh(gx, -50) + 0.06;
    const edge = (w, d, x, z) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(w, d), lineMat); m.rotation.x = -Math.PI / 2; m.position.set(x, py, z); s.add(m); };
    edge(pad.x1 - pad.x0, 0.4, (pad.x0 + pad.x1) / 2, -pad.t0); edge(pad.x1 - pad.x0, 0.4, (pad.x0 + pad.x1) / 2, -pad.t1);
    edge(0.4, pad.t1 - pad.t0, pad.x0, -(pad.t0 + pad.t1) / 2); edge(0.4, pad.t1 - pad.t0, pad.x1, -(pad.t0 + pad.t1) / 2);
    this.makePump(pad.x1 + 2.5, -50);
    // 로지(스키하우스)
    const lx = -150, lt = -70, ly = gh(lx, lt);
    add(new THREE.BoxGeometry(34, 8, 16), wood, lx, ly + 4, -lt);
    add(prism(36, 18, 7), roof, lx, ly + 8, -lt);
    for (let i = 0; i < 6; i++) add(new THREE.BoxGeometry(3, 2.4, 0.2), new THREE.MeshStandardMaterial({ color: 0xffd98a, emissive: 0xffb84a, emissiveIntensity: 0.0 }), lx - 13 + i * 5.2, ly + 4.2, -lt - 8.05).userData.window = true;
    this.lodgeWindows = s.children.filter(o => o.userData.window);
    const ls = new THREE.Mesh(new THREE.PlaneGeometry(14, 2.6), new THREE.MeshBasicMaterial({ map: textSprite('스키하우스', '#2b4c7e', '#fff') }));
    ls.position.set(lx, ly + 10.5, -lt - 9.2); ls.rotation.y = Math.PI; s.add(ls);
    this.boxes.push({ x0: lx - 17, x1: lx + 17, z0: -lt - 8, z1: -lt + 8 });
    // 매표소
    add(new THREE.BoxGeometry(6, 3.5, 4), wall, -95, gh(-95, -20) + 1.75, 20);
    this.boxes.push({ x0: -98, x1: -92, z0: 18, z1: 22 });
    // 주차장
    const px0 = 40, px1 = 150, pt0 = -125, pt1 = -78;
    const lot = new THREE.Mesh(new THREE.PlaneGeometry(px1 - px0, pt1 - pt0), new THREE.MeshStandardMaterial({ color: 0x4a4e55, roughness: 0.95 }));
    lot.rotation.x = -Math.PI / 2; lot.position.set((px0 + px1) / 2, gh(95, -100) + 0.04, -(pt0 + pt1) / 2); lot.receiveShadow = true; s.add(lot);
    const carGeo = mergeGeometries([
      new THREE.BoxGeometry(1.9, 0.8, 4.3).translate(0, 0.6, 0),
      new THREE.BoxGeometry(1.7, 0.65, 2.3).translate(0, 1.3, 0.2),
    ]);
    const cars = [];
    for (let row = 0; row < 3; row++) for (let i = 0; i < 18; i++) {
      if (this.r() < 0.35) continue;
      cars.push([px0 + 6 + i * 5.8, pt0 + 8 + row * 15]);
    }
    const carInst = new THREE.InstancedMesh(carGeo, new THREE.MeshStandardMaterial({ roughness: 0.35, metalness: 0.5 }), cars.length);
    const palette = [0xe8e8e8, 0x1c1c1c, 0x8a8f96, 0xb3262b, 0x2a4c8a, 0xf3f3f0, 0x3d5c3f];
    const m = new THREE.Matrix4();
    cars.forEach((c, i) => {
      m.makeTranslation(c[0], gh(c[0], c[1]) + 0.04, -c[1]);
      carInst.setMatrixAt(i, m);
      carInst.setColorAt(i, new THREE.Color(palette[Math.floor(this.r() * palette.length)]));
      this.circles.push({ x: c[0], z: -c[1], r: 2.3, kind: 'car' });
    });
    carInst.castShadow = true; s.add(carInst);
    // 베이스 가로등
    const lampSpots = [[-35, -40], [15, -40], [-120, -45], [-180, -45], [30, -60], [90, -70], [150, -70], [-100, 0], [0, 0], [-200, 10]];
    for (const [x, t] of lampSpots) this.makeLamp(x, t, false);
  }

  makePump(x, t) {
    const s = this.scene, y = gh(x, t);
    const m = new THREE.Mesh(new THREE.BoxGeometry(1.2, 2.2, 0.8), new THREE.MeshStandardMaterial({ color: 0x1f8f4a, roughness: 0.5 }));
    m.position.set(x, y + 1.1, -t); m.castShadow = true; s.add(m);
    const top = new THREE.Mesh(new THREE.BoxGeometry(1.4, 0.3, 1.0), new THREE.MeshStandardMaterial({ color: 0xffffff, emissive: 0xffffff, emissiveIntensity: 0.4 }));
    top.position.set(x, y + 2.35, -t); s.add(top);
    this.circles.push({ x, z: -t, r: 0.9, kind: 'pump' });
    return m;
  }

  makeLamp(x, t, slope) {
    const s = this.scene, y = gh(x, t);
    const h = slope ? 11 : 8;
    const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.18, h, 6), new THREE.MeshStandardMaterial({ color: 0x3b3f45, roughness: 0.5, metalness: 0.5 }));
    pole.position.set(x, y + h / 2, -t); s.add(pole);
    const headMat = new THREE.MeshStandardMaterial({ color: 0xfff3d6, emissive: 0xffd28a, emissiveIntensity: 0 });
    const head = new THREE.Mesh(new THREE.BoxGeometry(slope ? 1.6 : 0.8, 0.35, 0.8), headMat);
    head.position.set(x, y + h, -t); s.add(head);
    const L = { x, y: y + h - 0.5, z: -t, slope, pole, head, headMat };
    this.lampPos.push(L);
    this.circles.push({ x, z: -t, r: 0.4, kind: 'lamp', slope });
    return L;
  }

  // ---------- 슬로프 표시(폴·표지판·야간 조명탑) ----------
  buildPisteDecor() {
    const poleGeo = new THREE.CylinderGeometry(0.05, 0.05, 1.7, 5).translate(0, 0.85, 0);
    const poles = [];
    for (const sl of SLOPES) {
      for (let t = sl.tBot + 6; t < sl.tTop; t += 16) {
        const c = pisteCenter(sl, t);
        for (const side of [-1, 1]) poles.push([c + side * (sl.half + 1.2), t, sl]);
      }
      // 표지판
      const t0 = sl.tBot - 8, x0 = pisteCenter(sl, sl.tBot) + sl.half + 5;
      const y = gh(x0, t0);
      const post = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.1, 3, 6), new THREE.MeshStandardMaterial({ color: 0x555555 }));
      post.position.set(x0, y + 1.5, -t0); this.scene.add(post);
      const bg = sl.level === '최상급' ? '#111' : sl.color;
      const board = new THREE.Mesh(new THREE.PlaneGeometry(5, 1.25), new THREE.MeshBasicMaterial({ map: textSprite(`${sl.sym} ${sl.name} · ${sl.level}`, bg, '#fff', 512, 128, 52), side: THREE.DoubleSide }));
      board.position.set(x0, y + 3.3, -t0); board.rotation.y = Math.PI; this.scene.add(board);
      this.circles.push({ x: x0, z: -t0, r: 0.4, kind: 'sign' });
      // 야간 조명탑(시설 구매 시 표시)
      for (let t = sl.tBot + 10; t < sl.tTop; t += 45) {
        const side = (Math.floor(t / 45) % 2) ? 1 : -1;
        const L = this.makeLamp(pisteCenter(sl, t) + side * (sl.half + 4.5), t, true);
        L.pole.visible = false; L.head.visible = false;
      }
    }
    const inst = new THREE.InstancedMesh(poleGeo, new THREE.MeshStandardMaterial({ color: 0xff7a1a, emissive: 0x401500, roughness: 0.6 }), poles.length);
    const m = new THREE.Matrix4();
    poles.forEach((p, i) => { m.makeTranslation(p[0], gh(p[0], p[1]) + 0.3, -p[1]); inst.setMatrixAt(i, m); });
    this.scene.add(inst);
  }

  buildMidFuel() {
    const { x, t } = MID_FUEL, y = gh(x, t);
    const g = new THREE.Group(); this.scene.add(g);
    const padM = new THREE.Mesh(new THREE.PlaneGeometry(14, 14), new THREE.MeshStandardMaterial({ color: 0x5a5f66, roughness: 0.9 }));
    padM.rotation.x = -Math.PI / 2; padM.position.set(x, y + 0.08, -t); g.add(padM);
    const hut = new THREE.Mesh(new THREE.BoxGeometry(4, 3, 3), new THREE.MeshStandardMaterial({ color: 0x1f8f4a }));
    hut.position.set(x + 5, y + 1.5, -t - 5); hut.castShadow = true; g.add(hut);
    const sign = new THREE.Mesh(new THREE.PlaneGeometry(6, 1.3), new THREE.MeshBasicMaterial({ map: textSprite('중턱 급유소', '#1f8f4a', '#fff', 512, 110, 56), side: THREE.DoubleSide }));
    sign.position.set(x + 5, y + 4, -t - 5); sign.rotation.y = Math.PI; g.add(sign);
    this.midFuelGroup = g;
    g.visible = false;
    this.midFuelBox = { x0: x + 3, x1: x + 7, z0: -t - 6.5, z1: -t - 3.5 };
  }

  setFacilities(f) {
    this.midFuelGroup.visible = !!f.fuel;
    this.activeBoxes = this.boxes.concat(f.fuel ? [this.midFuelBox] : []);
    for (const L of this.lampPos) if (L.slope) { L.pole.visible = !!f.lights; L.head.visible = !!f.lights; }
    this.slopeLights = !!f.lights;
  }

  updateLamps(camPos, night) {
    const on = night > 0.35;
    const act = this.lampPos.filter(L => !L.slope || this.slopeLights);
    for (const L of act) L.headMat.emissiveIntensity = on ? 3 : 0;
    for (const w of this.lodgeWindows) w.material.emissiveIntensity = on ? 1.2 : 0;
    if (!on) { for (const p of this.pool) p.intensity = 0; return; }
    act.sort((a, b) => ((a.x - camPos.x) ** 2 + (a.z - camPos.z) ** 2) - ((b.x - camPos.x) ** 2 + (b.z - camPos.z) ** 2));
    this.pool.forEach((p, i) => {
      const L = act[i];
      if (!L) { p.intensity = 0; return; }
      p.position.set(L.x, L.y, L.z); p.intensity = (L.slope ? 1400 : 700) * night;
      p.distance = L.slope ? 70 : 45;
    });
  }

  // ---------- 충돌 ----------
  indexCircles() {
    this.hash.clear();
    this.circles.forEach((c, i) => {
      const key = Math.floor(c.x / 10) + ',' + Math.floor(c.z / 10);
      if (!this.hash.has(key)) this.hash.set(key, []);
      this.hash.get(key).push(i);
    });
    this.activeBoxes = this.boxes.slice();
  }

  /** 반지름 r 원이 장애물과 겹치면 밀어낼 벡터와 종류를 돌려준다 */
  collide(x, z, r) {
    let px = 0, pz = 0, hit = null;
    const cx = Math.floor(x / 10), cz = Math.floor(z / 10);
    for (let a = cx - 1; a <= cx + 1; a++) for (let b = cz - 1; b <= cz + 1; b++) {
      const arr = this.hash.get(a + ',' + b); if (!arr) continue;
      for (const i of arr) {
        const c = this.circles[i];
        if (c.kind === 'lamp' && c.slope && !this.slopeLights) continue;
        const dx = x - c.x, dz = z - c.z, d = Math.hypot(dx, dz), m = r + c.r;
        if (d < m && d > 1e-4) { px += dx / d * (m - d); pz += dz / d * (m - d); hit = c.kind; }
      }
    }
    for (const b of this.activeBoxes) {
      const qx = clamp(x, b.x0, b.x1), qz = clamp(z, b.z0, b.z1);
      const dx = x - qx, dz = z - qz, d = Math.hypot(dx, dz);
      if (d < r) {
        if (d > 1e-4) { px += dx / d * (r - d); pz += dz / d * (r - d); }
        else { px += (x < (b.x0 + b.x1) / 2 ? -1 : 1) * r; }
        hit = 'building';
      }
    }
    if (x < MAP.x0 + 3) { px += MAP.x0 + 3 - x; hit = 'edge'; }
    if (x > MAP.x1 - 3) { px -= x - (MAP.x1 - 3); hit = 'edge'; }
    if (-z < MAP.t0 + 3) { pz -= (MAP.t0 + 3) - (-z); hit = 'edge'; }
    if (-z > MAP.t1 - 3) { pz += (-z) - (MAP.t1 - 3); hit = 'edge'; }
    return hit ? { px, pz, hit } : null;
  }
}
