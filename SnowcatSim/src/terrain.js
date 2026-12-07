import * as THREE from 'three';
import { SLOPES, MAP, OFF_DEPTH, smooth } from './config.js';
import { fbm } from './noise.js';

// 슬로프마다 경사가 일정한 "고원(plateau)"을 두고, 사이에 능선(숲)을 둔다.
const PLAT = SLOPES.map(s => ({ c: s.cx, h: s.half + 16, g: s.grade }));

export function gradeAt(x) {
  const P = PLAT;
  if (x < P[0].c - P[0].h) return P[0].g + ((P[0].c - P[0].h) - x) * 0.004;
  for (let i = 0; i < P.length; i++) {
    if (x <= P[i].c + P[i].h) return P[i].g;
    if (i < P.length - 1 && x < P[i + 1].c - P[i + 1].h) {
      const a = P[i].c + P[i].h, b = P[i + 1].c - P[i + 1].h;
      return P[i].g + (P[i + 1].g - P[i].g) * smooth(a, b, x);
    }
  }
  const L = P[P.length - 1];
  return L.g + (x - (L.c + L.h)) * 0.004;
}

export function ridgeAt(x) {
  const P = PLAT;
  for (let i = 0; i < P.length - 1; i++) {
    const a = P[i].c + P[i].h, b = P[i + 1].c - P[i + 1].h;
    if (x > a && x < b) return 7 * Math.sin(Math.PI * (x - a) / (b - a));
  }
  const l = P[0].c - P[0].h;
  if (x < l) return Math.min(40, (l - x) * 0.35);
  const r = P[P.length - 1].c + P[P.length - 1].h;
  if (x > r) return Math.min(40, (x - r) * 0.35);
  return 0;
}

export function distToPlateau(x) {
  let d = 1e9;
  for (const p of PLAT) d = Math.min(d, Math.max(0, Math.abs(x - p.c) - p.h));
  return d;
}

export function ramp(t) {
  if (t < 50) return 0;
  if (t < 90) return (t - 50) * (t - 50) / 80;
  return t - 70;
}

/** 눈 아래 지면 높이 */
export function baseHeight(x, z) {
  const t = -z;
  let h = gradeAt(x) * ramp(t);
  h += ridgeAt(x) * smooth(20, 110, t);
  const dc = distToPlateau(x);
  const amp = 0.4 + Math.min(1, dc / 18) * 3.2;
  h += fbm(x / 48, t / 48, 3) * amp * smooth(10, 70, t) + fbm(x / 90 + 7, t / 90, 2) * 0.6;
  if (t > 430) h += (t - 430) * (t - 430) * 0.006;
  if (t < -100) h += (-100 - t) * (-100 - t) * 0.012;
  return h;
}

function insideDomainBy(x, t) {
  let best = -1e9;
  for (const s of SLOPES) {
    const d = s.dom;
    const m = Math.min(x - d.x0, d.x1 - x, t - d.t0, d.t1 - t);
    if (m > best) best = m;
  }
  return best;
}

/** 정설 구역 밖을 덮는 거친 지형 메시(변형되지 않음) */
export function buildTerrainMesh() {
  const step = 5;
  const nx = Math.floor((MAP.x1 - MAP.x0) / step) + 1;
  const nt = Math.floor((MAP.t1 - MAP.t0) / step) + 1;
  const pos = new Float32Array(nx * nt * 3);
  const col = new Float32Array(nx * nt * 3);
  for (let j = 0; j < nt; j++) {
    for (let i = 0; i < nx; i++) {
      const x = MAP.x0 + i * step, t = MAP.t0 + j * step, z = -t;
      const b = baseHeight(x, z);
      let y = b + OFF_DEPTH;
      if (insideDomainBy(x, t) >= 5.5) y = b - 2.0; // 정설 격자 메시 아래로 숨김
      const k = (j * nx + i) * 3;
      pos[k] = x; pos[k + 1] = y; pos[k + 2] = z;
      const gx = (baseHeight(x + 2, z) - baseHeight(x - 2, z)) / 4;
      const gz = (baseHeight(x, z + 2) - baseHeight(x, z - 2)) / 4;
      const steep = Math.hypot(gx, gz);
      const rock = smooth(0.75, 1.05, steep);
      const v = 0.03 * fbm(x / 9, t / 9, 2);
      let r = 0.9 + v, g = 0.93 + v, bl = 0.98 + v;
      if (t < 45 && t > -110) { r = 0.86; g = 0.88; bl = 0.92; }
      r = r * (1 - rock) + 0.40 * rock; g = g * (1 - rock) + 0.40 * rock; bl = bl * (1 - rock) + 0.43 * rock;
      col[k] = r; col[k + 1] = g; col[k + 2] = bl;
    }
  }
  const idx = [];
  for (let j = 0; j < nt - 1; j++) for (let i = 0; i < nx - 1; i++) {
    const a = j * nx + i, b = a + 1, c = a + nx, d = c + 1;
    idx.push(a, c, b, b, c, d);
  }
  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  geo.setAttribute('color', new THREE.BufferAttribute(col, 3));
  geo.setIndex(idx);
  geo.computeVertexNormals();
  const mat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.92, metalness: 0, polygonOffset: true, polygonOffsetFactor: 2, polygonOffsetUnits: 4 });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.receiveShadow = true;
  return mesh;
}
